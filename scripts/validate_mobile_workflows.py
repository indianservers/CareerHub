"""Read-only mobile interaction checks against the rendered Flutter preview."""
import argparse
import asyncio
import json
import re
import base64
from pathlib import Path
from playwright.async_api import async_playwright
from validate_mobile_ui import semantics


async def click(page,label):
    print('Clicking '+label,flush=True)
    choices=[page.get_by_role('button',name=label,exact=True),page.get_by_role('tab',name=label,exact=True),page.get_by_text(label,exact=True),page.get_by_label(label,exact=True)]
    for choice in choices:
        if await choice.count():
            await choice.first.click(timeout=15000)
            await page.wait_for_timeout(400)
            return
    raise RuntimeError('Accessible control not found: '+label)


async def capture(page, path):
    # Capture Chrome pixels directly; avoids Playwright waiting for web-font
    # promises after a same-document Flutter history transition.
    cdp=await page.context.new_cdp_session(page)
    result=await cdp.send('Page.captureScreenshot', {'format':'png'})
    Path(path).write_bytes(base64.b64decode(result['data']))
    await cdp.detach()


async def enter(page, control, value):
    # Flutter semantics inputs proxy a focused native editing element.
    await control.click()
    await page.wait_for_timeout(200)
    await page.keyboard.insert_text(value)
    await page.wait_for_timeout(300)


async def run(args):
    preview=json.loads(args.preview.read_text(encoding='utf-8'))
    accounts=json.loads(args.accounts.read_text(encoding='utf-8'))
    if accounts.get('synthetic') is not True:
        raise RuntimeError('Synthetic accounts only')
    args.output.mkdir(parents=True,exist_ok=True)
    results=[]
    if args.roles_only:
        previous=json.loads((args.output/'workflows.json').read_text(encoding='utf-8'))
        results=[r for r in previous if r['workflow'] not in ['assistant-role-navigation','student-role-navigation']]
    async with async_playwright() as playwright:
        browser=await playwright.chromium.launch(executable_path=str(args.chrome),headless=True)
        context=await browser.new_context(viewport={'width':390,'height':844},device_scale_factor=1)
        login=await context.request.post(preview['api']+'/auth/login',data=accounts['officer'])
        if login.status!=200:raise RuntimeError('Synthetic officer sign-in failed')
        page=await context.new_page();queries=[]
        page.on('dialog', lambda dialog: dialog.accept())
        page.set_default_timeout(15000)
        page.set_default_navigation_timeout(20000)
        page.on('request',lambda request:queries.append(request.url) if request.method=='POST' and request.url.endswith('/student-directory/query') else None)
        async def visit(route):
            nonlocal page
            await page.close()
            page=await context.new_page()
            page.on('dialog',lambda dialog: dialog.accept())
            page.on('request',lambda request:queries.append(request.url) if request.method=='POST' and request.url.endswith('/student-directory/query') else None)
            await page.goto(preview['web']+'/#'+route,wait_until='load')
            await page.wait_for_load_state('networkidle')
            await semantics(page);await page.wait_for_timeout(1000)
        async def check(name,work):
            print('Starting '+name,flush=True)
            try:
                await asyncio.wait_for(work(),timeout=75)
                results.append({'workflow':name,'status':'passed'})
            except Exception as error:
                results.append({'workflow':name,'status':'failed','error':(type(error).__name__+': '+str(error))[:500]})
                try:await capture(page,args.output/(name+'-failure.png'),timeout=5000)
                except Exception:pass
            print(name+': '+str(results[-1]),flush=True)
        async def filters():
            await visit('/students')
            await enter(page,page.get_by_role('textbox',name=re.compile('Search students')),'SYNTHETIC')
            await page.wait_for_timeout(800)
            count=len(queries)
            await click(page,'Filters (0)');await click(page,'Academic details')
            await enter(page,page.get_by_role('textbox',name=re.compile('CGPA min')),'8')
            await page.wait_for_timeout(600)
            assert len(queries)==count,'Filter editing made premature network requests'
            await capture(page,args.output/'student-filter-sheet.png')
            await click(page,'Apply filters');await page.wait_for_timeout(800)
            print('Applied filters; checking query count',flush=True)
            assert len(queries)==count+1,'Apply must issue exactly one directory query'
            await click(page,'View student profile');await page.wait_for_timeout(700)
            print('Testing browser Back',flush=True)
            await page.evaluate('history.back()')
            await page.wait_for_timeout(1200)
            print('Returned URL: '+page.url,flush=True)
            assert 'min_cgpa' in page.url,'Browser back lost directory filters'
            # URL restoration is checked here; static directory pixels are
            # captured separately by validate_mobile_ui.py.
        if not args.roles_only: await check('student-search-filters-back',filters)
        async def editor():
            await visit('/forms/builder')
            await click(page,'Add question')
            await enter(page,page.get_by_role('textbox',name=re.compile('Find question type')),'short')
            await click(page,'Short Text')
            await click(page,'Rules')
            await enter(page,page.get_by_role('textbox',name='Label',exact=True),'QA mobile question')
            await click(page,'Preview')
            assert await page.get_by_role('textbox',name=re.compile('QA mobile question')).count()>0
            save=page.get_by_role('button',name='Save draft',exact=True)
            bounds=await save.bounding_box()
            assert bounds and bounds['y']+bounds['height']<=844,'Save is outside the viewport'
            await capture(page,args.output/'mobile-form-preview.png')
        if not args.roles_only: await check('form-builder-question-rules-preview',editor)
        async def drive():
            await visit('/pool-drives');await click(page,'Create pool drive')
            await capture(page,args.output/'mobile-drive-basic.png')
            await click(page,'Go to step');await click(page,'2. Eligibility')
            assert await page.get_by_role('textbox',name=re.compile('Minimum overall CGPA')).count()>0
            await capture(page,args.output/'mobile-drive-eligibility.png')
        if not args.roles_only: await check('pool-drive-wizard',drive)
        await context.close()
        for role in ['assistant','eligible']:
            scoped=await browser.new_context(viewport={'width':390,'height':844})
            credentials={key:accounts[role][key] for key in ['email','password']}
            response=await scoped.request.post(preview['api']+'/auth/login',data=credentials)
            if response.status!=200:
                results.append({'workflow':role+'-navigation','status':'failed','error':'Synthetic sign-in failed'});continue
            p=await scoped.new_page();await p.goto(preview['web']+'/#/',wait_until='networkidle');await semantics(p);await p.wait_for_timeout(1000)
            await capture(p,args.output/(role+'-home.png'))
            if role=='eligible':
                await p.goto(preview['web']+'/#/forms',wait_until='networkidle')
                await semantics(p);await p.wait_for_timeout(1000)
                denied=await p.get_by_text('You do not have permission to view this workspace.',exact=True).or_(p.get_by_label('You do not have permission to view this workspace.',exact=True)).count()
                create=await p.get_by_role('button',name='Create form',exact=True).count()
                results.append({'workflow':'student-role-navigation','status':'passed' if denied>0 and create==0 else 'failed','permission_messages':denied,'create_actions':create})
                await capture(p,args.output/'student-forms-permission.png')
            else:
                await p.goto(preview['web']+'/#/forms',wait_until='networkidle');await semantics(p);await p.wait_for_timeout(1000)
                try:
                    await click(p,'Record actions')
                    await p.wait_for_timeout(800)
                    duplicates=await p.get_by_role('menuitem',name='Duplicate',exact=True).or_(p.get_by_label('Duplicate',exact=True)).count()
                    publish=await p.get_by_role('menuitem',name='Publish new version',exact=True).or_(p.get_by_label('Publish new version',exact=True)).count()
                    results.append({'workflow':'assistant-role-navigation','status':'passed' if duplicates>0 and publish==0 else 'failed','duplicate_actions':duplicates,'publish_actions':publish})
                    await capture(p,args.output/'assistant-form-actions.png')
                except Exception as error:
                    results.append({'workflow':'assistant-role-navigation','status':'failed','error':str(error)[:300]})
            await scoped.close()
        await browser.close()
    (args.output/'workflows.json').write_text(json.dumps(results,indent=2),encoding='utf-8')
    print(json.dumps(results,indent=2))


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--roles-only',action='store_true')
    parser.add_argument('--preview',type=Path,required=True)
    parser.add_argument('--accounts',type=Path,required=True)
    parser.add_argument('--output',type=Path,default=Path('outputs/mobile-first/workflows'))
    parser.add_argument('--chrome',type=Path,default=Path(r'C:\Program Files\Google\Chrome\Application\chrome.exe'))
    asyncio.run(run(parser.parse_args()))
