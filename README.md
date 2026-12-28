# SecondChance

SecondChance is a native GNUstep desktop application written in
Objective-C 1.0 style with manual memory management.

![SecondChance login window](Documentation/SecondChance.png)

## Build and launch

Use GNUstep Make, GNUstep Base and GUI development headers, a GNUstep
graphics backend with OpenGL support, an Objective-C compiler, pkg-config,
libcurl (7.62 or later), libxml2, OpenGL and GLU development files.
The world view uses a desktop OpenGL compatibility context. In a shell
configured for GNUstep, run

```sh
make
openapp ./SecondChance.app
```

You can also open SecondChance.app from a GNUstep workspace manager.

## Log in

1. Choose Second Life (Agni), Second Life Beta (Aditi), or Custom grid.
   For a custom grid, enter the operator's full XML-RPC login URL.
2. Enter your account name and password. Leave the surname as Resident
   for a single-name account. Enter a one-time code if you use MFA.
3. Set the starting location to `last`, `home`, or a region such as
   `uri:Region&128&128&25`.
4. Optionally select **List available simulator services after login**.
   This contacts the seed URL supplied by the grid, which can be on
   another host, and shows supported services from a short list.
5. Click **Log In**. The window remains responsive while the request
   runs. After authentication, the app opens a UDP circuit to the
   simulator. Click **Cancel** to stop the pending handshake. The region
   window opens after both the region handshake and arrival confirmation.

Use a trusted endpoint and credentials unique to that grid. The legacy
password digest is reusable as a credential. HTTPS certificate verification
is enabled. Only allow unencrypted HTTP for isolated testing. This setting
also permits HTTP seed URLs. The app does not save credentials. It sends
the one-time code only on a challenge, retrying once. It refuses redirects
and does not accept grid terms on your behalf.

## Region view

![Local simulator test region](Documentation/World.png)

The teal figure represents your avatar. The camera follows the position
reported by the simulator. Movement, collision handling and flight permission
depend on the simulator. Click the world view to restore keyboard focus.

| Input | Action |
| --- | --- |
| W / S or up / down arrows | Move forward or backward |
| A / D | Strafe left or right |
| Left / right arrows | Turn the avatar and camera |
| Space | Jump or rise in flight |
| C | Crouch or descend in flight |
| F | Toggle flight |
| Drag / scroll | Orbit the avatar / zoom |
| R | Reset the camera behind the avatar |

Releasing a key stops that input. Losing keyboard focus releases held
movement controls while preserving flight mode. Hover over the status
line to see the optional service discovery result.
Click **Log Out** or close the region window to send a logout request
and return to the login screen. Logout is best effort. The client closes
the socket without waiting for a reply.

The client handles one IPv4 simulator at a time. It acknowledges reliable
messages, retries lost requests, exchanges ping packets and sends periodic
agent updates. Simulator UDP traffic is unencrypted, even with HTTPS login.
The client returns to the login screen if the handshake exceeds 20 seconds
or an established connection receives no packets for 45 seconds.

The renderer decodes 16 metre land patches in a 256 metre region. It draws
a shaded landscape, animated water, soft ground shadows, simple trees and
box, sphere, cylinder and triangular prism approximations. It generates
grass, wood and masonry textures locally. Avatars use articulated figures
with a walking cycle driven by position updates. The local avatar also
has a flight pose. Until the simulator identifies the local avatar, the
camera and figure use the arrival position.

The app does not reproduce grid-specific avatar appearances, mesh assets,
attachments, linked children, downloaded textures or simulator animations.
Region crossings are unsupported. The screenshot shows the synthetic test
region. Live grid compatibility is unverified.

## Tests

Run `make check` with Python 3, Xvfb with GLX, xauth and xvfb-run installed.
The GUI tests use local HTTP and UDP servers and synthetic credentials.
They exercise authentication, circuit retries, duplicate handshakes,
acknowledgments, pings, agent updates, terrain and object decoding,
OpenGL drawing and logout. Keyboard tests check the outgoing agent control
flags and rotation, then verify that the client tracks simulator position
updates. No Linden Lab credentials are needed.

## Use from Objective-C

Compile SCGridClient.m with the same flags and libraries as the app.
Initialize libcurl before creating a client and clean it up after use.
SCController.m demonstrates running network requests on a worker thread
and returning the result to the main thread.

The login method returns a dictionary of scalar fields as strings including
`agent_id`, `session_id`, and, when provided, `seed_capability`. Nested
inventory data is skipped. Pass the dictionary to
`-capabilities:forSession:error:` with an array of service names. The result
maps names to URLs. Keep both dictionaries private. The client derives
grid-specific device identifiers from the endpoint, host name and local
user name. Grids with additional viewer requirements may reject login.

## Protocol references

- [AgentUpdate message](https://wiki.secondlife.com/wiki/AgentUpdate)
- [Linden Lab control flags](https://github.com/secondlife/viewer/blob/develop/indra/llcommon/indra_constants.h)
- [Linden Lab UDP message definitions](https://github.com/secondlife/viewer/blob/develop/scripts/messages/message_template.msg)
- [LLUDP packet layout](https://wiki.secondlife.com/wiki/Packet_Layout)
- [Land layer packets](https://wiki.secondlife.com/wiki/LayerData)
- [OpenMetaverse terrain format reference](https://github.com/openmetaversefoundation/libopenmetaverse/blob/master/OpenMetaverse/TerrainCompressor.cs)
- [Linden Lab grid definitions](https://github.com/secondlife/viewer/blob/develop/indra/newview/llviewernetwork.cpp)
- [Linden Lab login parameters](https://github.com/secondlife/viewer/blob/develop/indra/newview/lllogininstance.cpp)
- [OpenSimulator login protocol](https://opensimulator.dev/wiki/SimulatorLoginProtocol)

Licensed under GPL version 3. See COPYING.
