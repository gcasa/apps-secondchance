# Gregory Casamento <greg.casamento@gmail.com>
# SPDX-License-Identifier: GPL-3.0-only

from simulator import Simulator, agent, session
import assets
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

    def do_GET(self):
        data = {f"/asset?animation_id={assets.animation}": assets.nod,
                f"/asset?texture_id={assets.texture}": assets.jpeg2000,
                f"/asset?mesh_id={assets.mesh}": assets.triangle}
        if self.path not in data:
            self.send_error(404)
            return
        self.send_response(200)
        self.end_headers()
        self.wfile.write(data[self.path]())

    def do_POST(self):
        data = self.rfile.read(int(self.headers["Content-Length"]))
        calls.append((self.path, self.headers["Content-Type"], data))
        if self.path == "/redirect":
            self.send_response(307)
            self.send_header("Location", "/login")
            self.end_headers()
            return
        if self.path in ("/seed", "/island", "/inlet"):
            body = ("<llsd><map><key>GetTexture</key>"
                    f"<uri>{grid}/asset</uri>"
                    "<key>MapLayer</key><string>private</string>"
                    f"<key>ViewerAsset</key><uri>{grid}/asset</uri>"
                    f"<key>FetchInventoryDescendents2</key>"
                    f"<uri>{grid}/inventory</uri>"
                    f"<key>EventQueueGet</key><uri>{grid}/events"
                    f"{self.path}</uri>"
                    "</map></llsd>")
        elif self.path.startswith("/events/"):
            if (self.path == "/events/island" and "map" in island.messages
                    and not server.crossed):
                server.crossed = True
                event = ("<key>message</key><string>CrossedRegion</string>"
                         "<key>body</key><map><key>RegionData</key><array><map>"
                         "<key>SimIP</key><binary>fwAAAQ==</binary>"
                         f"<key>SimPort</key><integer>{inlet.port}</integer>"
                         "<key>SeedCapability</key>"
                         f"<uri>{grid}/inlet</uri></map></array></map>")
            elif "teleport" in sim.messages and not server.transferred:
                server.transferred = True
                event = ("<key>message</key><string>TeleportFinish</string>"
                         "<key>body</key><map><key>Info</key><array><map>"
                         "<key>SimIP</key><binary>fwAAAQ==</binary>"
                         f"<key>SimPort</key><integer>{island.port}</integer>"
                         "<key>SeedCapability</key>"
                         f"<uri>{grid}/island</uri></map></array></map>")
            else:
                event = ("<key>message</key>"
                         "<string>AgentGroupDataUpdate</string>"
                         "<key>body</key><map><key>GroupData</key><array><map>"
                         f"<key>GroupID</key><uuid>{assets.group}</uuid>"
                         "<key>GroupName</key><string>Lab</string>"
                         "</map></array></map>")
            body = ("<llsd><map><key>id</key><integer>1</integer>"
                    f"<key>events</key><array><map>{event}</map>"
                    "</array></map></llsd>")
        elif self.path == "/inventory":
            body = ("<llsd><map><key>folders</key><array><map>"
                    "<key>items</key><array><map>"
                    f"<key>parent_id</key><uuid>{assets.root}</uuid>"
                    f"<key>item_id</key><uuid>{assets.item}</uuid>"
                    f"<key>asset_id</key><uuid>{assets.texture}</uuid>"
                    "<key>flags</key><integer>4</integer>"
                    "<key>type</key><string>clothing</string>"
                    "<key>name</key><string>Sky</string></map></array>"
                    "</map></array></map></llsd>")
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
                fields["buddy-list"] = [{"buddy_id": str(assets.friend)}]
                fields["inventory-root"] = [{"folder_id": str(assets.root)}]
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
    island = Simulator(second=b"Island")
    inlet = Simulator(second=b"Marina")
    server.crossed = False
    server.transferred = False
    grid = "http://127.0.0.1:%d" % server.server_port
    threading.Thread(target=server.serve_forever, daemon=True).start()
    subprocess.run(["xvfb-run", "-a", sys.argv[1], grid],
                   check=True, timeout=30)
    assert server.transferred and any(c[0] == "/island" for c in calls)
    assert server.crossed and any(c[0] == "/inlet" for c in calls)
    calls = [c for c in calls if not c[0].startswith("/events/")
             and c[0] not in ("/inlet", "/island", "/inventory")]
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
    inlet.join(2)
    assert {"chat", "im", "group", "sit", "stand", "touch",
            "wear", "folder", "attach", "detach", "create", "edit",
            "teleport"} <= sim.messages, sim.messages
    assert sim.turned and sim.x > 132
    expected = {1, 2, 4, 8, 10, 16, 256, 8192, 8208}
    assert expected <= set(sim.controls), sim.controls
    assert sim.controls[-1] == 0
    assert inlet.logout and sim.updates >= 2 and sim.replies == 1
    assert sim.ping and sim.pongs == 1 and sim.acks == 3
    server.shutdown()
print("GUI grid integration tests passed")
