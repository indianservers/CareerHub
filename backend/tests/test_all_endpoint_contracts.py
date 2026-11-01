"""Reject malformed requests across every registered API operation and role.

State changes are confined to the disposable fixture database; provider transports
are disabled. This complements successful workflow tests, rather than claiming
that a rejected request is a successful end-to-end execution.
"""
import json,re
from pathlib import Path
import pytest
from backend.app.main import app
from backend.app.core import settings
from .conftest import sign_in

@pytest.mark.asyncio
async def test_every_api_operation_handles_missing_or_malformed_input(client,monkeypatch,tmp_path):
    for key,value in {'external_delivery_enabled':False,'smtp_host':'','whatsapp_access_token':None,
      'ruhi_api_url':'','matching_ai_url':'','discovery_ai_url':'','apollo_api_key':None,'hunter_api_key':None,
      'crunchbase_api_key':None,'outreach_demo':False,'placement_matching_demo':False,'company_discovery_demo':False,
      'contact_discovery_demo':False,'google_drive_client_id':'','calendar_google_client_id':'','calendar_outlook_client_id':''}.items():
        monkeypatch.setattr(settings(),key,value)
    schema=app.openapi();records=[];failures=[]
    operations=[(method.upper(),path) for path,methods in schema['paths'].items() for method in methods if method in {'get','post','put','patch','delete'}]
    operations.sort(key=lambda op:('/auth/' in op[1],op[1],op[0]))
    for role in ['officer','assistant','student','anonymous']:
        client.cookies.clear();client.headers.pop('Authorization',None)
        if role!='anonymous':await sign_in(client,role)
        for method,template in operations:
            path=re.sub(r'\{[^}]+\}','invalid-audit-value',template)
            response=await client.request(method,path,**({'json':{}} if method!='GET' else {}))
            records.append({'role':role,'method':method,'template':template,'status':response.status_code})
            # Missing provider configuration deliberately returns 503.
            expected_unconfigured=response.status_code==503 and any(word in response.text.lower() for word in ['configur','disabled','unavailable'])
            if response.status_code>=500 and not expected_unconfigured:
                failures.append((role,method,template,response.status_code,response.text[:400]))
    output=Path(__file__).resolve().parents[2]/'.runtime'/'all-api-contract-results.json'
    output.write_text(json.dumps({'operation_count':len(operations),'requests':records,'unexpected_server_errors':failures},indent=2),encoding='utf-8')
    assert not failures,failures
