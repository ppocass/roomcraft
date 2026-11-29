import json
L=[l for l in open('/tmp/rc-mcp-out.jsonl').read().splitlines() if l.strip()]
R=[json.loads(l) for l in L]
assert len(R)==9,(len(R),L)
by={}
for r in R:
    if isinstance(r,list): by['batch']=r
    else: by[r.get('id')]=r
i=by[1]['result'];assert i['protocolVersion']=='2025-06-18' and i['serverInfo']['name']=='roomcraft-demo' and i['capabilities']['tools']['listChanged'] is True,i
assert {t['name'] for t in by[2]['result']['tools']}=={'echo','add','fail'}
assert all('inputSchema' in t and t['inputSchema']['type']=='object' for t in by[2]['result']['tools'])
r3=by[3]['result'];assert r3['content']==[{'type':'text','text':'5'}] and r3.get('isError',False) is False,r3
assert by[4]['error']['code']==-32602
assert by[5]['error']['code']==-32601
assert by['s6']['result']['isError'] is True and by['s6']['result']['content'][0]['type']=='text'
assert by[7]['result']['protocolVersion']=='2025-06-18'
assert len(by['batch'])==1 and by['batch'][0]['id']==8 and by['batch'][0]['result']=={}
assert by[None]['error']['code']==-32700
assert all(r['jsonrpc']=='2.0' for r in R if isinstance(r,dict))
print('MCP OK')