#!/usr/bin/env python3
"""Private loopback-only qualification of the genuine Swift URLSession client.
Requires independently built native origin and separately generated proof fixtures.
No production URL or installed player data is used. Temporary DB is removed.
"""
import http.client, http.server, os, pathlib, subprocess, sys, tempfile, threading, time
binary, server_source, resources, proof_fixture, scratch, probe = map(pathlib.Path, sys.argv[1:7])
with tempfile.TemporaryDirectory(prefix='lemmings-client-origin-',dir=scratch) as tmp:
    db=pathlib.Path(tmp)/'scores.sqlite3'
    origin=subprocess.Popen([str(binary),'--serve-test',str(server_source/'Documentation/ForumChallenges'),str(resources),'20815',str(db),'0','22000'],stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
    try:
        ready=origin.stdout.readline().strip()
        assert ready.startswith('READY 127.0.0.1:'), 'Private origin not ready'
        port=int(ready.rsplit(':',1)[1])
        class Proxy(http.server.BaseHTTPRequestHandler):
            def log_message(self,*_): pass
            def do_GET(self): self.forward()
            def do_POST(self): self.forward()
            def forward(self):
                assert self.path.startswith('/lemmings-challenges/v1/')
                length=int(self.headers.get('Content-Length','0'))
                body=self.rfile.read(length) if length else None
                # The loopback harness mirrors only the path-stripping reverse
                # proxy; pace writes to obey the actual origin's rate budget.
                if self.command=='POST': time.sleep(.58)
                conn=http.client.HTTPConnection('127.0.0.1',port,timeout=40)
                try:
                    conn.request(self.command,self.path.removeprefix('/lemmings-challenges'),body,{'Content-Type':'application/json'} if body else {})
                    res=conn.getresponse(); payload=res.read()
                    self.send_response(res.status)
                    self.send_header('Content-Type',res.getheader('Content-Type'))
                    self.send_header('Cache-Control','no-store')
                    self.send_header('Content-Length',str(len(payload)))
                    self.end_headers(); self.wfile.write(payload)
                finally:conn.close()
        with http.server.HTTPServer(('127.0.0.1',0),Proxy) as proxy:
            worker=threading.Thread(target=proxy.serve_forever,daemon=True);worker.start()
            try:
                env=dict(os.environ,FORUM_HTTP_PORT=str(proxy.server_port),FORUM_HTTP_FIXTURES=str(proof_fixture))
                subprocess.run(['nice','-n15','swift','test','--skip-build','--jobs','2','--scratch-path',str(scratch/'SwiftPM'),'--filter','ForumOnlineTransportTests'],cwd=probe,env=env,check=True)
            finally:proxy.shutdown();worker.join()
    finally:
        origin.terminate();out,err=origin.communicate(timeout=5)
        assert not out and not err,'Unexpected origin logs'
