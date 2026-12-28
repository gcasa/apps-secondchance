# Gregory Casamento <greg.casamento@gmail.com>
# SPDX-License-Identifier: GPL-3.0-only

from simulator import Simulator, agent, session
import hashlib
import http.server
import subprocess
import sys
import threading
import xml.etree.ElementTree as ET
import xmlrpc.client as rpc

calls = []
password = "some<&secret"
digest = "$1$" + hashlib.md5(password.encode()).hexdigest()


class Grid(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        data = self.rfile.read(int(self.headers["Content-Length"]))
        calls.append((self.path, self.headers["Content-Type"], data))
        if self.path == "/redirect":
            self.send_response(307)
            self.send_header("Location", "/login")
            self.end_headers()
            return
        if self.path == "/seed":
            body = ("<llsd><map><key>GetTexture</key>"
                    "<uri>https://example.org/private</uri>"
                    "<key>MapLayer</key><string>private</string></map></llsd>")
        elif self.path == "/bad":
            body = "<xml"
        elif self.path == "/fault":
            body = rpc.dumps(rpc.Fault(3, "private"))
        else:
            fields = dict(login="true", session_id="private",
                          agent_id="private", sim_port=1234,
                          seed_capability=grid + "/seed")
            if self.path == "/login" and not rpc.loads(data)[0][0]["token"]:
                fields.update(login="false", reason="mfa_challenge",
                              mfa_hash="private&challenge")
            if self.path == "/login":
                fields.update(sim_ip="127.0.0.1", sim_port=sim.port,
                              circuit_code=1234567, agent_id=str(agent),
                              session_id=str(session))
            if self.path == "/deny":
                fields.update(login="false", reason="mfa_challenge")
            if self.path == "/partial":
                del fields["session_id"]
            if self.path == "/bool":
                fields["login"] = True
            body = rpc.dumps((fields,), methodresponse=True)
        self.send_response(200)
        self.end_headers()
        self.wfile.write(body.encode())


with http.server.HTTPServer(("127.0.0.1", 0), Grid) as server:
    sim = Simulator()
    grid = "http://127.0.0.1:%d" % server.server_port
    threading.Thread(target=server.serve_forever, daemon=True).start()
    subprocess.run(["xvfb-run", "-a", sys.argv[1], grid],
                   check=True, timeout=20)
    assert [call[0] for call in calls] == [
        "/login", "/login", "/seed", "/bool", "/fault", "/bad",
        "/redirect", "/deny", "/partial"]
    start = "uri:Test&128&128&25"
    initial, login, seed = calls[:3]
    assert rpc.loads(initial[2])[0][0]["token"] == ""
    assert rpc.loads(login[2])[0][0]["mfa_hash"] == "private&challenge"
    assert login[:2] == ("/login", "text/xml")
    (fields,), method = rpc.loads(login[2])
    assert method == "login_to_simulator"
    assert fields["first"] == "A&B" and fields["last"] == "O'Neil"
    assert fields["passwd"] == digest and fields["token"] == "123456"
    assert fields["start"] == start and fields["agree_to_tos"] is False
    assert seed[:2] == ("/seed", "application/llsd+xml")
    assert ET.fromstring(seed[2]).findtext("array/string") == "EventQueueGet"
    (fields,), method = rpc.loads(calls[3][2])
    assert fields["last"] == "Resident" and fields["start"] == "last"
    sim.join(2)
    assert sim.turned and sim.x > 132
    expected = {1, 2, 4, 8, 10, 16, 256, 8192, 8208}
    assert expected <= set(sim.controls), sim.controls
    assert sim.controls[-1] == 0
    assert sim.logout and sim.updates >= 2 and sim.replies == 1
    assert sim.ping and sim.pongs == 1 and sim.acks == 3
    server.shutdown()
print("GUI grid integration tests passed")
