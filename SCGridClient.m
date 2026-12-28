/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import "SCGridClient.h"
#import "SCProtocol.h"
#import <GNUstepBase/NSData+GNUstepBase.h>
#include <curl/curl.h>
#include <libxml/parser.h>

static id
failure(NSError **error, NSString *message)
{
  if (error)
    {
      NSDictionary *info = [NSDictionary dictionaryWithObject: message
                                    forKey: NSLocalizedDescriptionKey];
      *error = [NSError errorWithDomain: @"SecondChance" code: 1
                              userInfo: info];
    }
  return nil;
}

static BOOL
validURL(NSString *url, BOOL allowHTTP)
{
  CURLU *parts;
  BOOL valid;

  if (![[url lowercaseString] hasPrefix: @"https://"]
      && !(allowHTTP && [[url lowercaseString] hasPrefix: @"http://"]))
    return NO;
  parts = curl_url();
  if (!parts)
    return NO;
  valid = curl_url_set(parts, CURLUPART_URL, [url UTF8String],
                       CURLU_DISALLOW_USER) == CURLUE_OK;
  curl_url_cleanup(parts);
  return valid;
}

static size_t
receiveData(char *bytes, size_t size, size_t count, void *context)
{
  NSMutableData *data = (NSMutableData *)context;
  size_t length = size * count;

  if (length > 8 * 1024 * 1024 - [data length])
    return 0;
  [data appendBytes: bytes length: length];
  return length;
}

static NSData *
request(NSString *url, NSString *body, const char *type, NSError **error)
{
  NSMutableData *data = [NSMutableData data];
  CURL *curl = curl_easy_init();
  struct curl_slist *headers = curl_slist_append(NULL, type);
  CURLcode status = CURLE_FAILED_INIT;
  long code = 0;


  if (curl && headers)
    {
      curl_easy_setopt(curl, CURLOPT_URL, [url UTF8String]);
      curl_easy_setopt(curl, CURLOPT_HTTPHEADER, headers);
      if (body)
        curl_easy_setopt(curl, CURLOPT_POSTFIELDS, [body UTF8String]);
      curl_easy_setopt(curl, CURLOPT_USERAGENT, "SecondChance/0.1");
      curl_easy_setopt(curl, CURLOPT_TIMEOUT, 45L);
      curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT, 10L);
      curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, receiveData);
      curl_easy_setopt(curl, CURLOPT_WRITEDATA, data);
      status = curl_easy_perform(curl);
      curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &code);
    }
  curl_slist_free_all(headers);
  curl_easy_cleanup(curl);
  if (status != CURLE_OK)
    {
      failure(error, [NSString stringWithUTF8String:
                                 curl_easy_strerror(status)]);
      return NULL;
    }
  if (code < 200 || code >= 300)
    {
      failure(error, [NSString stringWithFormat: @"HTTP %ld", code]);
      return NULL;
    }
  return data;
}

NSData *
SCRequest(NSString *url, NSString *post, BOOL allowHTTP)
{
  if (![url isKindOfClass: [NSString class]] || !validURL(url, allowHTTP))
    return nil;
  return request(url, post, "Content-Type: application/llsd+xml", NULL);
}

static xmlDocPtr
postXML(NSString *url, NSString *body, const char *type, NSError **error)
{
  NSData *data = request(url, body, type, error);
  xmlDocPtr doc;

  if (!data)
    return NULL;
  doc = xmlReadMemory([data bytes], (int)[data length], NULL, NULL,
                      XML_PARSE_NONET | XML_PARSE_NOERROR
                      | XML_PARSE_NOWARNING);
  if (!doc || doc->intSubset || doc->extSubset)
    {
      xmlFreeDoc(doc);
      failure(error, @"Invalid XML response");
      return NULL;
    }
  return doc;
}

NSString *
SCXML(NSString *value)
{
  xmlChar *bytes = xmlEncodeSpecialChars(NULL, BAD_CAST [value UTF8String]);
  NSString *result = [NSString stringWithUTF8String: (const char *)bytes];

  xmlFree(bytes);
  return result;
}

static BOOL
named(xmlNodePtr node, const char *name)
{
  return node && xmlStrEqual(node->name, BAD_CAST name);
}

static xmlNodePtr
child(xmlNodePtr parent, const char *name)
{
  xmlNodePtr node;

  if (parent)
    for (node = xmlFirstElementChild(parent); node;
         node = xmlNextElementSibling(node))
      if (named(node, name))
        return node;
  return NULL;
}

static NSString *
content(xmlNodePtr node)
{
  xmlChar *bytes = xmlNodeGetContent(node);
  NSString *result = [NSString stringWithUTF8String: (const char *)bytes];

  xmlFree(bytes);
  return result;
}

/* Decode the scalar, list and map forms used by XML-RPC and LLSD. */
static id
decode(xmlNodePtr node, int depth)
{
  xmlNodePtr item;
  BOOL rpc = named(node, "struct");

  if (!node || depth > 24)
    return nil;
  if (named(node, "array"))
    {
      NSMutableArray *values = [NSMutableArray array];

      if (child(node, "data"))
        node = child(node, "data");
      for (item = xmlFirstElementChild(node); item;
           item = xmlNextElementSibling(item))
        {
          id value = decode(item, depth + 1);

          if (value)
            [values addObject: value];
        }
      return values;
    }
  if (named(node, "map") || rpc)
    {
      NSMutableDictionary *map = [NSMutableDictionary dictionary];

      for (item = xmlFirstElementChild(node); item;
           item = xmlNextElementSibling(item))
        {
          xmlNodePtr key = rpc ? child(item, "name") : item;
          id value;

          if (!rpc)
            item = xmlNextElementSibling(item);
          if (!key || !item)
            return nil;
          value = decode(rpc ? child(item, "value") : item, depth + 1);
          if (value)
            [map setObject: value forKey: content(key)];
        }
      return map;
    }
  if (named(node, "value") && xmlFirstElementChild(node))
    return decode(xmlFirstElementChild(node), depth + 1);
  if (named(node, "binary"))
    return AUTORELEASE([[NSData alloc]
      initWithBase64EncodedString: content(node)
      options: NSDataBase64DecodingIgnoreUnknownCharacters]);
  return content(node);
}

id
SCParseLLSD(NSData *data)
{
  xmlDocPtr doc;
  xmlNodePtr root;
  id value = nil;

  if (![data length])
    return nil;
  doc = xmlReadMemory([data bytes], [data length], NULL, NULL,
                      XML_PARSE_NONET | XML_PARSE_NOERROR
                      | XML_PARSE_NOWARNING);
  if (!doc)
    return nil;
  root = xmlDocGetRootElement(doc);
  if (!doc->intSubset && !doc->extSubset && named(root, "llsd"))
    value = decode(xmlFirstElementChild(root), 0);
  xmlFreeDoc(doc);
  return value;
}

static NSDictionary *
loginFields(xmlDocPtr doc, NSString **challenge, NSError **error)
{
  xmlNodePtr root = xmlDocGetRootElement(doc);
  xmlNodePtr param = child(child(root, "params"), "param");
  xmlNodePtr record = child(child(param, "value"), "struct");
  xmlNodePtr member;
  NSMutableDictionary *fields = [NSMutableDictionary dictionary];
  NSString *login;
  NSString *reason;

  if (child(root, "fault"))
    return failure(error, @"Login service returned an XML-RPC fault");
  if (!named(root, "methodResponse") || !record)
    return failure(error, @"Expected an XML-RPC login response");
  for (member = xmlFirstElementChild(record); member;
       member = xmlNextElementSibling(member))
    {
      xmlNodePtr key = child(member, "name");
      xmlNodePtr value = child(member, "value");
      xmlNodePtr type;

      if (!key || !value)
        continue;
      type = xmlFirstElementChild(value);
      if (named(type, "array"))
        {
          NSString *name = content(key);

          if ([name isEqual: @"inventory-root"] || [name isEqual: @"buddy-list"]
              || [name isEqual: @"inventory-skeleton"])
            [fields setObject: decode(type, 0) forKey: name];
        }
      else if (!type || named(type, "string") || named(type, "boolean")
          || named(type, "i4") || named(type, "int") || named(type, "i8"))
        [fields setObject: content(type ? type : value) forKey: content(key)];
    }
  login = [fields objectForKey: @"login"];
  if ([login isEqual: @"indeterminate"])
    return failure(error, @"Grid requested a login redirect");
  if (![login isEqual: @"true"] && ![login isEqual: @"1"])
    {
      reason = [fields objectForKey: @"reason"];
      if ([reason isEqual: @"tos"] || [reason isEqual: @"critical"])
        return failure(error, @"Review the grid notice in its viewer first");
      if ([reason isEqual: @"mfa_challenge"])
        {
          if (challenge)
            {
              *challenge = [fields objectForKey: @"mfa_hash"];
              if (!*challenge)
                *challenge = @"";
              return nil;
            }
          return failure(error, @"Enter a valid one-time code.");
        }
      return failure(error, @"Login rejected or missing login status");
    }
  if (![[fields objectForKey: @"session_id"] length]
      || ![[fields objectForKey: @"agent_id"] length])
    return failure(error, @"Missing login session identifiers");
  return fields;
}

static NSString *
digest(NSString *string)
{
  NSData *data = [string dataUsingEncoding: NSUTF8StringEncoding];

  return [[[data md5Digest] hexadecimalRepresentation] lowercaseString];
}

@implementation SCGridClient

- (id) initWithGrid: (NSString *)grid allowHTTP: (BOOL)allowHTTP
{
  self = [super init];
  if (self)
    {
      if ([grid isEqual: @"agni"] || [grid isEqual: @"aditi"])
        grid = [NSString stringWithFormat:
          @"https://login.%@.lindenlab.com/cgi-bin/login.cgi", grid];
      if (!validURL(grid, allowHTTP))
        {
          RELEASE(self);
          return nil;
        }
      ASSIGNCOPY(_endpoint, grid);
      _allowHTTP = allowHTTP;
    }
  return self;
}

- (void) dealloc
{
  DESTROY(_endpoint);
  DEALLOC;
}

- (NSString *) endpoint
{
  return _endpoint;
}

- (NSDictionary *) loginFirst: (NSString *)first
                         last: (NSString *)last
                     password: (NSString *)password
                        token: (NSString *)token
                        start: (NSString *)start
                        error: (NSError **)error
{
  NSMutableString *body = [NSMutableString stringWithString:
    @"<?xml version=\"1.0\"?><methodCall>"
    @"<methodName>login_to_simulator</methodName>"
    @"<params><param><value><struct>"];
  NSString *machine = [NSString stringWithFormat: @"%@/%@/%@", _endpoint,
                        [[NSProcessInfo processInfo] hostName], NSUserName()];
  NSDictionary *fields;
  NSEnumerator *keys;
  NSString *key;
  xmlDocPtr doc;
  NSDictionary *session;
  NSString *challenge = nil;
  NSString *request;
  BOOL retry = NO;

  if (![first length] || ![last length] || ![password length])
    return failure(error, @"Name and password required");
  fields = [NSDictionary dictionaryWithObjectsAndKeys:
    first, @"first", last, @"last",
    [@"$1$" stringByAppendingString: digest(password)], @"passwd",
    start ? start : @"last", @"start",
    @"SecondChance", @"channel", @"0.1.0.0", @"version",
#ifdef __APPLE__
    @"mac", @"platform",
#elif defined(_WIN32)
    @"win", @"platform",
#else
    @"lnx", @"platform",
#endif
    digest(machine), @"mac",
    digest([machine stringByAppendingString: @"/id0"]), @"id0", nil];
  keys = [fields keyEnumerator];
  while ((key = [keys nextObject]))
    [body appendFormat: @"<member><name>%@</name><value><string>%@"
                         @"</string></value></member>",
                         key, SCXML([fields objectForKey: key])];
  [body appendString:
    @"<member><name>agree_to_tos</name><value><boolean>0</boolean>"
    @"</value></member><member><name>read_critical</name>"
    @"<value><boolean>0</boolean></value></member>"
    @"<member><name>last_exec_event</name><value><int>0</int></value></member>"
    @"<member><name>options</name><value><array><data>"
    @"<value><string>inventory-root</string></value>"
    @"<value><string>inventory-skeleton</string></value>"
    @"<value><string>buddy-list</string></value>"
    @"</data></array></value></member>"];
  /* Only send a one-time code if this endpoint requests MFA. */
  do
    {
      request = [body stringByAppendingFormat:
        @"<member><name>token</name><value><string>%@</string></value>"
        @"</member><member><name>mfa_hash</name><value><string>%@"
        @"</string></value></member></struct></value></param></params>"
        @"</methodCall>", retry ? SCXML(token) : @"",
        retry ? SCXML(challenge) : @""];
      doc = postXML(_endpoint, request, "Content-Type: text/xml", error);
      if (!doc)
        return nil;
      session = loginFields(doc, !retry && [token length] ? &challenge : NULL,
                            error);
      xmlFreeDoc(doc);
      retry = !retry && challenge != nil;
    }
  while (retry);
  return session;
}

- (NSDictionary *) capabilities: (NSArray *)names
                     forSession: (NSDictionary *)session
                          error: (NSError **)error
{
  NSString *url = [session objectForKey: @"seed_capability"];
  NSMutableString *body = [NSMutableString stringWithString: @"<llsd><array>"];
  NSEnumerator *items = [names objectEnumerator];
  NSString *name;
  xmlDocPtr doc;
  xmlNodePtr root, map, key;
  NSMutableDictionary *result = [NSMutableDictionary dictionary];

  if (!validURL(url, _allowHTTP))
    return failure(error, @"Missing or disallowed seed URL");
  while ((name = [items nextObject]))
    [body appendFormat: @"<string>%@</string>", SCXML(name)];
  [body appendString: @"</array></llsd>"];
  doc = postXML(url, body, "Content-Type: application/llsd+xml", error);
  if (!doc)
    return nil;
  root = xmlDocGetRootElement(doc);
  map = child(root, "map");
  if (!named(root, "llsd") || !map)
    result = failure(error, @"Expected an LLSD capability map");
  else
    for (key = xmlFirstElementChild(map); key; )
      {
        xmlNodePtr value = xmlNextElementSibling(key);

        if (!named(key, "key") || !value)
          {
            result = failure(error, @"Malformed capability map");
            break;
          }
        if (named(value, "uri") || named(value, "string"))
          [result setObject: content(value) forKey: content(key)];
        key = xmlNextElementSibling(value);
      }
  xmlFreeDoc(doc);
  return result;
}

@end

