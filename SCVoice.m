/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import "SCVoice.h"
#import "SCProtocol.h"
#include <math.h>

#ifdef SC_WEBRTC
#include <glib-object.h>

/* Opaque GStreamer 1.x APIs for installations with runtime plugins and
   GLib headers. The SDP description is the public two-field boxed type. */
typedef struct { int type; void *sdp; } Description;
extern gboolean gst_init_check(int *, char ***, GError **);
extern void *gst_parse_launch(const char *, GError **);
extern void *gst_bin_get_by_name(void *, const char *);
extern int gst_element_set_state(void *, int);
extern void *gst_promise_new(void);
extern int gst_promise_wait(void *);
extern const void *gst_promise_get_reply(void *);
extern void gst_promise_unref(void *);
extern const GValue *gst_structure_get_value(const void *, const char *);
extern char *gst_sdp_message_as_text(const void *);
extern int gst_sdp_message_new_from_text(const char *, void **);
extern Description *gst_webrtc_session_description_new(int, void *);
extern void gst_webrtc_session_description_free(Description *);

/* Keep ICE from changing the user's router configuration. */
static void
disableMapping(void *peer)
{
  GObject *ice = NULL, *agent = NULL;

  g_object_get(peer, "ice-agent", &ice, NULL);
  if (!ice)
    return;
  if (g_object_class_find_property(G_OBJECT_GET_CLASS(ice), "agent"))
    g_object_get(ice, "agent", &agent, NULL);
  if (agent)
    {
      if (g_object_class_find_property(G_OBJECT_GET_CLASS(agent), "upnp"))
        g_object_set(agent, "upnp", FALSE, NULL);
      g_object_unref(agent);
    }
  g_object_unref(ice);
}

static void
opened(void *channel, void *context)
{
  g_signal_emit_by_name(channel, "send-string", "{\"j\":{\"p\":true}}");
}

static void
setDescription(void *peer, const char *signal, Description *desc)
{
  void *promise = gst_promise_new();

  g_signal_emit_by_name(peer, signal, desc, promise);
  gst_promise_wait(promise);
  gst_promise_unref(promise);
}

static NSString *
localSDP(void *peer, BOOL answer)
{
  void *promise = gst_promise_new();
  const void *reply;
  const GValue *value;
  Description *desc = NULL;
  NSString *result = nil;
  int i;

  g_signal_emit_by_name(peer, answer ? "create-answer" : "create-offer",
                        NULL, promise);
  gst_promise_wait(promise);
  reply = gst_promise_get_reply(promise);
  value = reply
    ? gst_structure_get_value(reply, answer ? "answer" : "offer") : NULL;
  if (value)
    desc = g_value_get_boxed(value);
  if (desc)
    {
      setDescription(peer, "set-local-description", desc);
      for (i = 0; i < 60; i++)
        {
          int state = 0;

          g_object_get(peer, "ice-gathering-state", &state, NULL);
          if (state == 2)
            break;
          g_usleep(50000);
        }
      desc = NULL;
      g_object_get(peer, "local-description", &desc, NULL);
      if (desc)
        {
          char *sdp = gst_sdp_message_as_text(desc->sdp);

          result = [NSString stringWithUTF8String: sdp];
          g_free(sdp);
          gst_webrtc_session_description_free(desc);
        }
    }
  gst_promise_unref(promise);
  return result;
}

#ifdef SC_TESTING
static gint frames;

static void
received(void *sink, void *buffer, void *pad, void *context)
{
  g_atomic_int_inc(&frames);
}

/* Two local peers negotiate Opus without opening any audio device. */
BOOL
SCVoiceLoopback(void)
{
  const char *description =
    "webrtcbin name=peer bundle-policy=max-bundle "
    "audiotestsrc is-live=true wave=silence ! audioconvert ! audioresample "
    "! volume name=mic mute=true ! opusenc ! rtpopuspay pt=111 "
    "! application/x-rtp,media=audio,encoding-name=OPUS,payload=111,"
    "clock-rate=48000 ! peer. peer. ! queue ! rtpopusdepay ! opusdec "
    "! audioconvert ! audioresample ! fakesink name=out signal-handoffs=true";
  void *pipelines[2] = {NULL,NULL}, *peers[2] = {NULL,NULL};
  void *channel = NULL;
  int i;

  if (!gst_init_check(NULL, NULL, NULL))
    return NO;
  for (i = 0; i < 2; i++)
    {
      GError *error = NULL;
      void *sink;

      pipelines[i] = gst_parse_launch(description, &error);
      if (error)
        {
          NSLog(@"GStreamer %s",error->message);
          g_error_free(error);
          goto done;
        }
      peers[i] = gst_bin_get_by_name(pipelines[i],"peer");
      disableMapping(peers[i]);
      sink = gst_bin_get_by_name(pipelines[i],"out");
      g_signal_connect(sink,"handoff",G_CALLBACK(received),NULL);
      g_object_unref(sink);
      if (!gst_element_set_state(pipelines[i],4))
        goto done;
    }
  g_signal_emit_by_name(peers[0],"create-data-channel","SLData",NULL,&channel);
  g_usleep(200000);
  for (i = 0; i < 2; i++)
    {
      NSString *sdp = localSDP(peers[i], i);
      void *message = NULL;
      Description *desc;

      if (![sdp length] || gst_sdp_message_new_from_text([sdp UTF8String],
                                                        &message))
        goto done;
      desc = gst_webrtc_session_description_new(i ? 3 : 1, message);
      setDescription(peers[1-i], "set-remote-description", desc);
      gst_webrtc_session_description_free(desc);
    }
  for (i = 0; i < 100 && g_atomic_int_get(&frames) < 5; i++)
    g_usleep(50000);
done:
  for (i = 0; i < 2; i++)
    {
      if (pipelines[i])
        gst_element_set_state(pipelines[i],1);
      if (peers[i])
        g_object_unref(peers[i]);
      if (pipelines[i])
        g_object_unref(pipelines[i]);
    }
  if (channel)
    g_object_unref(channel);
  return g_atomic_int_get(&frames) >= 5;
}

#endif
#endif

@implementation SCVoice

- (id) initWithSimulator: (SCSimulator *)sim
{
  self = [super init];
  if (self)
    {
      ASSIGN(_sim, sim);
      ASSIGN(_url, [sim->capabilities objectForKey:
        @"ProvisionVoiceAccountRequest"]);
    }
  return self;
}

- (void) dealloc
{
#ifdef SC_WEBRTC
  if (_pipeline)
    gst_element_set_state(_pipeline, 1);
  if (_channel)
    g_object_unref(_channel);
  if (_peer)
    g_object_unref(_peer);
  if (_pipeline)
    g_object_unref(_pipeline);
#endif
  DESTROY(_url);
  DESTROY(_session);
  DESTROY(_sim);
  DEALLOC;
}

- (void) logout: (NSString *)uid
{
  ENTER_POOL
    NSString *body = [NSString stringWithFormat:
      @"<llsd><map><key>voice_server_type</key><string>webrtc</string>"
      @"<key>viewer_session</key><uuid>%@</uuid>"
      @"<key>logout</key><boolean>true</boolean></map></llsd>",SCXML(uid)];

    SCRequest(_url, body, NO);
  LEAVE_POOL
}

- (BOOL) live
{
  return _live;
}

- (void) stop
{
  if (_stopped)
    return;
  _stopped = YES;
  _live = NO;
#ifdef SC_WEBRTC
  if (_pipeline)
    gst_element_set_state(_pipeline, 1);
#endif
  if (_session)
    [NSThread detachNewThreadSelector: @selector(logout:)
                            toTarget: self withObject: _session];
  [_sim record: @"Voice off."];
}

- (void) mute: (BOOL)muted
{
#ifdef SC_WEBRTC
  if (_pipeline && !_stopped && _session)
    {
      void *volume = gst_bin_get_by_name(_pipeline, "mic");

      if (volume)
        {
          _live = !muted;
          g_object_set(volume, "mute", (gboolean)muted, NULL);
          g_object_unref(volume);
          [_sim record: muted ? @"Microphone muted." : @"Microphone live."];
          return;
        }
    }
#endif
  [_sim record: @"Join voice before changing the microphone."];
}

- (void) position
{
#ifdef SC_WEBRTC
  int state = 0;
  SCScene *scene = [_sim scene];

  if (!_channel || !_session || _stopped)
    return;
  g_object_get(_channel, "ready-state", &state, NULL);
  if (state == 2)
    {
      NSString *pos = [NSString stringWithFormat:
        @"{\"x\":%d,\"y\":%d,\"z\":%d}",(int)(100*scene->center[0]),
        (int)(100*scene->center[1]),(int)(100*scene->center[2])];
      NSString *rot = [NSString stringWithFormat:
        @"{\"x\":0,\"y\":0,\"z\":%d,\"w\":%d}",
        (int)(100*sin(scene->heading/2)),(int)(100*cos(scene->heading/2))];
      NSString *data = [NSString stringWithFormat:
        @"{\"sp\":%@,\"lp\":%@,\"sh\":%@,\"lh\":%@}",pos,pos,rot,rot];

      g_signal_emit_by_name(_channel, "send-string", [data UTF8String]);
    }
#endif
}

#ifdef SC_WEBRTC
- (void) answer: (NSDictionary *)reply
{
  id jsep = [reply objectForKey: @"jsep"];
  id sdp = [jsep isKindOfClass: [NSDictionary class]]
         ? [jsep objectForKey: @"sdp"] : nil;
  NSString *uid = [reply objectForKey: @"viewer_session"];
  void *message = NULL;

  if ([uid isKindOfClass: [NSString class]])
    ASSIGN(_session, uid);
  if (_stopped)
    {
      if (_session)
        [NSThread detachNewThreadSelector: @selector(logout:)
                                toTarget: self withObject: _session];
      return;
    }
  if (_session && [sdp isKindOfClass: [NSString class]]
      && !gst_sdp_message_new_from_text([sdp UTF8String], &message))
    {
      Description *desc = gst_webrtc_session_description_new(3, message);

      setDescription(_peer, "set-remote-description", desc);
      gst_webrtc_session_description_free(desc);
      [_sim record: @"Voice negotiated. Microphone muted."];
    }
  else
    {
      [_sim record: @"Voice negotiation failed."];
      [self stop];
    }
}

- (void) negotiate: (id)sender
{
  ENTER_POOL
    NSString *sdp = localSDP(_peer, NO);
    id reply = nil;

    if ([sdp length])
      {
        NSString *body = [NSString stringWithFormat:
          @"<llsd><map><key>channel_type</key><string>local</string>"
          @"<key>voice_server_type</key><string>webrtc</string>"
          @"<key>jsep</key><map><key>type</key><string>offer</string>"
          @"<key>sdp</key><string>%@</string></map></map></llsd>",SCXML(sdp)];

        reply = SCParseLLSD(SCRequest(_url, body, NO));
      }
    if (![reply isKindOfClass: [NSDictionary class]])
      reply = nil;
    [self performSelectorOnMainThread: @selector(answer:) withObject: reply
                        waitUntilDone: NO];
  LEAVE_POOL
}

#endif

- (void) join
{
#ifdef SC_WEBRTC
  GError *error = NULL;

  if (![[_url lowercaseString] hasPrefix: @"https://"])
    {
      [_sim record: @"This region has no secure WebRTC voice capability."];
      return;
    }
  if (gst_init_check(NULL, NULL, &error))
    _pipeline = gst_parse_launch(
      "webrtcbin name=peer bundle-policy=max-bundle "
      "autoaudiosrc ! audioconvert ! audioresample ! volume name=mic mute=true "
      "! opusenc ! rtpopuspay pt=111 ! application/x-rtp,media=audio,"
      "encoding-name=OPUS,payload=111,clock-rate=48000 ! peer. "
      "peer. ! queue ! rtpopusdepay ! opusdec ! audioconvert ! "
      "audioresample ! autoaudiosink", &error);
  if (_pipeline && !error)
    _peer = gst_bin_get_by_name(_pipeline, "peer");
  if (_peer)
    disableMapping(_peer);
  if (!_peer || !gst_element_set_state(_pipeline, 4))
    {
      [_sim record: @"Voice needs GStreamer WebRTC, Opus and audio devices."];
      if (error)
        g_error_free(error);
      [self stop];
      return;
    }
  g_signal_emit_by_name(_peer, "create-data-channel", "SLData", NULL,
                        &_channel);
  if (_channel)
    g_signal_connect(_channel, "on-open", G_CALLBACK(opened), NULL);
  [_sim record: @"Starting local voice with microphone muted…"];
  [NSThread detachNewThreadSelector: @selector(negotiate:)
                          toTarget: self withObject: nil];
#else
  [_sim record: @"Voice requires a build with GStreamer WebRTC."];
#endif
}

@end

