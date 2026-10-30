"""Render the actual Flutter web application with Playwright and synthetic users.

No credentials are printed or written into results. Requires an existing preview
JSON containing web/api URLs and a synthetic account file. Screenshots are the
rendered app, not HTML mockups. The script does not mutate recruitment records.
"""
import argparse
import asyncio
import json
import re
from pathlib import Path
from datetime import datetime, timezone
from playwright.async_api import async_playwright

VIEWPORTS = [(360,800),(390,844),(430,932),(768,1024),(1440,900)]


async def semantics(page):
    placeholder = page.locator('flt-semantics-placeholder')
    if await placeholder.count():
        await placeholder.first.evaluate('(element) => element.click()')


async def run(args):
    preview = json.loads(args.preview.read_text(encoding='utf-8'))
    accounts = json.loads(args.accounts.read_text(encoding='utf-8'))
    if accounts.get('synthetic') is not True:
        raise RuntimeError('Visual acceptance requires explicitly synthetic users')
    args.output.mkdir(parents=True, exist_ok=True)
    report = {'started_at':datetime.now(timezone.utc).isoformat(),'viewports':VIEWPORTS,'screenshots':[],'failures':[],'console_errors':[],'scope':'Synthetic users; read-only UI navigation'}
    routes = [('/', 'home'),('/students','students'),('/students/'+accounts['eligible']['student_id'],'student-profile'),('/students/add','student-registration'),('/companies','companies'),('/contacts','contacts'),('/drives','drives'),('/pool-drives','pool-drives'),('/external-students','external-students'),('/forms','forms'),('/forms/builder','form-builder'),('/reports','reports'),('/notifications','notifications'),('/settings','settings')]
    fixture_path=args.preview.parent/'fixtures.json'
    if fixture_path.exists():
        fixtures=json.loads(fixture_path.read_text(encoding='utf-8'))
        routes += [(fixtures['form_path'],'public-form'),(fixtures['drive_path'],'public-registration')]
    async with async_playwright() as playwright:
        browser = await playwright.chromium.launch(executable_path=str(args.chrome),headless=True)
        context = await browser.new_context(viewport={'width':390,'height':844},device_scale_factor=1)
        login = await context.request.post(preview['api']+'/auth/login',data=accounts['officer'])
        if login.status != 200:
            raise RuntimeError('Synthetic officer sign-in failed: '+str(login.status))
        page = await context.new_page()
        page.on('pageerror',lambda error:report['console_errors'].append(str(error)[:500]))
        for width,height in VIEWPORTS:
            await page.set_viewport_size({'width':width,'height':height})
            for route,name in routes:
                try:
                    await page.goto(preview['web']+'/#'+route,wait_until='load')
                    await page.wait_for_selector('flutter-view',timeout=30000)
                    await page.wait_for_load_state('networkidle',timeout=30000)
                    await semantics(page)
                    await page.wait_for_timeout(500)
                    overflow = await page.evaluate('document.documentElement.scrollWidth>window.innerWidth')
                    file = args.output/f'{name}-{width}x{height}.png'
                    await page.screenshot(path=str(file))
                    report['screenshots'].append({'route':route,'viewport':[width,height],'path':str(file.resolve()),'document_horizontal_overflow':overflow,'final_url':page.url})
                    if overflow:
                        report['failures'].append({'route':route,'viewport':[width,height],'error':'Document horizontal overflow'})
                    print(f'Rendered {name} at {width}x{height}',flush=True)
                except Exception as error:
                    report['failures'].append({'route':route,'viewport':[width,height],'error':str(error)[:300]})
            # Smallest requested edge widths are separately captured for the shell.
        for width in [320,375,1024]:
            await page.set_viewport_size({'width':width,'height':900 if width>600 else 800})
            await page.goto(preview['web']+'/#/',wait_until='networkidle')
            await semantics(page)
            file=args.output/f'home-edge-{width}.png'
            await page.screenshot(path=str(file))
            report['screenshots'].append({'route':'/','viewport':[width,900 if width>600 else 800],'path':str(file.resolve())})
        if args.all_routes:
            source=Path(__file__).resolve().parents[1]/'frontend/lib/main.dart'
            paths=set(re.findall(r"path:\s*'([^']+)'",source.read_text(encoding='utf-8')))
            checked={route for route,_ in routes}
            await page.set_viewport_size({'width':360,'height':800})
            for route in sorted(paths-checked-{'/loading','/login','/grid-performance'}):
                if ':' in route:
                    continue
                try:
                    await page.goto(preview['web']+'/#'+route,wait_until='networkidle')
                    await semantics(page)
                    await page.wait_for_timeout(300)
                    file=args.output/('route-'+route.strip('/').replace('/','-')+'-360x800.png')
                    await page.screenshot(path=str(file))
                    report['screenshots'].append({'route':route,'viewport':[360,800],'path':str(file.resolve()),'final_url':page.url})
                    print('Audited mobile route '+route,flush=True)
                except Exception as error:
                    report['failures'].append({'route':route,'viewport':[360,800],'error':str(error)[:300]})
        await context.close()
        anonymous=await browser.new_context(viewport={'width':390,'height':844},device_scale_factor=1)
        login_page=await anonymous.new_page()
        await login_page.goto(preview['web']+'/#/login',wait_until='networkidle')
        await semantics(login_page)
        await login_page.screenshot(path=str(args.output/'login-390x844.png'))
        report['screenshots'].append({'route':'/login','viewport':[390,844],'path':str((args.output/'login-390x844.png').resolve())})
        await browser.close()
    report['finished_at']=datetime.now(timezone.utc).isoformat()
    (args.output/'validation.json').write_text(json.dumps(report,indent=2),encoding='utf-8')
    print(json.dumps({'screenshots':len(report['screenshots']),'failures':len(report['failures']),'console_errors':len(report['console_errors'])}),flush=True)


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--preview',type=Path,required=True)
    parser.add_argument('--accounts',type=Path,required=True)
    parser.add_argument('--output',type=Path,default=Path('outputs/mobile-first'))
    parser.add_argument('--chrome',type=Path,default=Path(r'C:\Program Files\Google\Chrome\Application\chrome.exe'))
    parser.add_argument('--all-routes',action='store_true')
    asyncio.run(run(parser.parse_args()))
