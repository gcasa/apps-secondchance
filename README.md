# SecondChance

SecondChance is a native GNUstep desktop application written in
Objective-C 1.0 style with manual memory management.

![SecondChance login window](Documentation/SecondChance.png)

## Build and launch

Use GNUstep Make, GNUstep Base and GUI development headers, a GNUstep
graphics backend with OpenGL support, an Objective-C compiler, pkg-config,
libcurl (7.62 or later), libxml2, libuuid, zlib, OpenJPEG 2, OpenGL and
GLU development files. For local voice install GLib development headers,
GStreamer 1.x with WebRTC, SDP, libnice, DTLS, SCTP, RTP, Opus and the
audio input/output plugins. The build detects WebRTC using pkg-config or
the Linux GStreamer runtime libraries.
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
4. Select **Show available services after login** to display the list.
   The client always queries the grid's seed URL for services needed by
   the world. The seed and service URLs can be on other hosts.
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

## World tools

![Minimap in the local test region](Documentation/Minimap.png)

Open **World tools** from the region window or the main menu. The upper
left menu chooses a section. The upper right menu selects a contact, group,
region or inventory entry. Choose an operation at the bottom, fill in the
text field when needed and click the action button.

- **Nearby chat** sends text to channel zero. Chat, IMs and notices share a
  session history. **Friends & IM** lists login buddies and incoming
  contacts. **Choose UUID** adds a recipient for the session. **Groups**
  lists returned memberships and supports activation and group chat.
- **Minimap** shows received terrain, objects and avatars. Click a point to
  fill in coordinates before teleporting. **World map** shows a 7 by 7
  region grid around the avatar. Search by name or request nearby regions,
  select a result and choose **Teleport** with local coordinates.
- **Inventory** browses folders, inspects entries, creates folders, renames
  items and previews texture assets. On a cache miss request the texture,
  then use **View texture** again after download. Refresh after a change.
- **Outfits** supports legacy wearable slots, attachment and detachment
  requests. Enter a name to save or restore a set of slot IDs for the
  account on this device. Attachments are managed separately. The grid
  must support the legacy wearable messages. Server-side outfit baking
  and current-outfit-folder synchronization are not implemented.
- **Build & interact** uses the object you click in the scene. The yellow
  outline marks the selected bounds. Touch, sit, stand or take a copy into
  the current inventory folder. Move and scale accept three numbers.
  Building a box, cylinder or sphere defaults to a point ahead of you.
  Edits are requests to the grid and depend on land and object permissions.
- **Preferences** saves draw distance, reflection settings and a fixed
  local time of day. Choose **Grid time** to follow simulator time again.
- **Voice** requires a secure WebRTC provisioning capability. **Join
  muted** opens the audio devices with the outgoing microphone muted.
  Choose **Unmute** to transmit. Closing World tools, leaving the region
  or logging out ends voice. Spatial updates use your position and
  orientation. Other voice backends and private voice calls are unsupported.

## Rendering and grid compatibility

The client processes IPv4 simulator UDP messages and LLSD event queue
events. It starts a replacement circuit on TeleportFinish or CrossedRegion
and switches worlds after arrival. It renders one region at a time.
UDP traffic is unencrypted even with HTTPS login. The handshake timeout
is 20 seconds and the established circuit timeout is 45 seconds.

Terrain uses 16 metre patches in a 256 metre region. The viewer draws
trees, simple primitives, linked children, JPEG2000 textures, sculpt maps
and static mesh triangles. It uses procedural materials when downloads
are unavailable. The region cache requests up to 256 assets, with an
8 MiB response limit and 128 MiB decoded image/mesh budget. Lighting
follows a sky cycle with fog, water reflections and soft ground shadows.

The articulated avatar approximates body proportions, maps baked head,
upper and lower textures and plays joint rotations from version 1.0
animation assets. The viewer does not reproduce the official avatar UV
layout, rigged mesh deformation, full animation blending, per-face
materials or all attachment points. Object picking and camera collision
use bounding boxes. The simulator resolves avatar movement and physics.

Screenshots and tests use local synthetic data. Compatibility with live
Linden Lab and third-party services has not been verified.

## Tests

Run `make check` with Python 3, Pillow with JPEG2000 support, Xvfb with
GLX, xauth and xvfb-run. The GUI suite uses local HTTP and UDP servers
with synthetic credentials. It exercises login, packet retransmission,
agent input, object updates, texture/mesh/animation decoding, chat, IM,
groups, inventory requests, sitting, editing, building and handoff through
three simulated regions. WebRTC builds also negotiate two local peers
and pass Opus audio from a test source to a dummy sink. The tests do not
open the microphone or contact a live grid.

## Use from Objective-C

Compile SCGridClient.m with the same flags and libraries as the app.
Initialize libcurl before creating a client and clean it up after use.
SCController.m demonstrates running network requests on a worker thread
and returning the result to the main thread.

The login method returns a dictionary with scalar fields as strings including
`agent_id`, `session_id`, and, when provided, `seed_capability`. Nested
inventory root, folder skeleton and buddy arrays are also returned.
Pass the dictionary to
`-capabilities:forSession:error:` with an array of service names. The result
maps names to URLs. Keep both dictionaries private. The client derives
grid-specific device identifiers from the endpoint, host name and local
user name. Grids with additional viewer requirements may reject login.

## Protocol references

- [Mesh asset format](https://wiki.secondlife.com/wiki/Mesh/Mesh_Asset_Format)
- [Linden Lab keyframe motions](https://github.com/secondlife/viewer/blob/develop/indra/llcharacter/llkeyframemotion.cpp)
- [Linden Lab WebRTC signaling](https://github.com/secondlife/viewer/blob/develop/indra/newview/llvoicewebrtc.cpp)
- [GStreamer webrtcbin](https://gstreamer.freedesktop.org/documentation/webrtc/)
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
