-- CrowdSec Bouncer — Kong Lua Plugin (Phase 13: DDoS Protection)
--
-- Queries the CrowdSec LAPI decisions endpoint for the client IP.
-- If the IP has an active 'ban' decision, the request is rejected with 403.
--
-- CrowdSec LAPI endpoint:
--   GET /v1/decisions?type=ban&ip=<client_ip>
--   Returns: 200 with JSON array if banned, 204 if not banned
--
-- Plugin configuration (set via Kong admin or declarative config):
--   config.crowdsec_url  — CrowdSec LAPI ClusterIP URL
--   config.api_key       — Bouncer API key (enrolled in CrowdSec)
--   config.cache_ttl     — Seconds to cache negative (not-banned) lookups
--
-- Performance: negative results are cached in Kong's shared memory to avoid
-- calling CrowdSec LAPI on every request for non-banned IPs.
--
-- NOTE: Kong 3.x uses a plain Lua module (no base_plugin class inheritance).

local http  = require "resty.http"
local cjson = require "cjson.safe"

-- Use ngx.shared dictionary for negative result cache (declared in Kong nginx template)
-- Falls back gracefully if the dict is not configured.
local CACHE_DICT_NAME = "crowdsec_cache"

-- ── Plugin descriptor (Kong 3.x PDK style) ───────────────────────────────────
local CrowdSecBouncer = {
  PRIORITY = 800,    -- run after request-enricher (900) but before upstream
  VERSION  = "1.0.0",
}

-- ── Helpers ──────────────────────────────────────────────────────────────────

--- Build the CrowdSec decisions URL for a given IP.
local function decisions_url(base_url, client_ip)
  return string.format("%s/v1/decisions?type=ban&ip=%s", base_url, client_ip)
end

--- Attempt to read a cached result from the shared dict.
--- Returns: "banned", "clean", or nil (cache miss).
local function cache_get(client_ip)
  local ok, dict = pcall(function() return ngx.shared[CACHE_DICT_NAME] end)
  if not ok or not dict then return nil end
  return dict:get(client_ip)
end

--- Store a result in the shared dict with TTL.
local function cache_set(client_ip, value, ttl)
  local ok, dict = pcall(function() return ngx.shared[CACHE_DICT_NAME] end)
  if not ok or not dict then return end
  dict:set(client_ip, value, ttl)
end

-- ── Main access handler ───────────────────────────────────────────────────────

function CrowdSecBouncer:access(conf)
  local client_ip = kong.client.get_ip()
  if not client_ip then
    kong.log.warn("[crowdsec-bouncer] Could not determine client IP, skipping check")
    return
  end

  -- Check negative cache first (avoids hitting LAPI for every clean request)
  local cached = cache_get(client_ip)
  if cached == "clean" then
    kong.response.set_header("X-CrowdSec-Cache", "hit-clean")
    return  -- not banned
  end
  if cached == "banned" then
    kong.log.warn(string.format("[crowdsec-bouncer] IP %s is banned (cached decision)", client_ip))
    return kong.response.exit(403, {
      message = "Access denied — your IP has been blocked by the security system.",
      code    = "DDOS_BLOCKED",
    })
  end

  -- ── Query CrowdSec LAPI ────────────────────────────────────────────────────
  local url     = decisions_url(conf.crowdsec_url, client_ip)
  local httpc   = http.new()
  httpc:set_timeout(conf.timeout_ms)

  local res, err = httpc:request_uri(url, {
    method  = "GET",
    headers = {
      ["X-Api-Key"] = conf.api_key,
      ["Accept"]    = "application/json",
    },
    ssl_verify = false,
  })

  if err then
    -- CrowdSec LAPI unreachable — fail open (allow request) to avoid blocking
    -- legitimate traffic if CrowdSec is restarting.
    kong.log.err(string.format("[crowdsec-bouncer] LAPI unreachable: %s — failing open", err))
    kong.response.set_header("X-CrowdSec-Status", "lapi-unavailable")
    return
  end

  kong.log.debug(string.format("[crowdsec-bouncer] LAPI response status=%d for ip=%s", res.status, client_ip))

  -- HTTP 204 = no active decision (not banned)
  if res.status == 204 then
    cache_set(client_ip, "clean", conf.cache_ttl)
    kong.response.set_header("X-CrowdSec-Cache", "miss-clean")
    return
  end

  -- HTTP 200 = active decisions found
  if res.status == 200 then
    local decisions, decode_err = cjson.decode(res.body)
    if decode_err then
      kong.log.err(string.format("[crowdsec-bouncer] Failed to decode LAPI response: %s", decode_err))
      return  -- fail open
    end

    -- Guard: cjson returns cjson.null (userdata) when the JSON value is `null`
    -- An empty or null decisions array means the IP is not banned.
    if not decisions or decisions == cjson.null or type(decisions) ~= "table" then
      cache_set(client_ip, "clean", conf.cache_ttl)
      kong.response.set_header("X-CrowdSec-Cache", "miss-clean")
      return
    end

    -- Check if any decision is a 'ban'
    if #decisions > 0 then
      for _, decision in ipairs(decisions) do
        if decision.type == "ban" then
          kong.log.warn(string.format(
            "[crowdsec-bouncer] Blocking IP %s — CrowdSec decision: %s (duration: %s, scenario: %s)",
            client_ip,
            decision.type,
            decision.duration or "unknown",
            decision.scenario or "unknown"
          ))
          -- Cache the ban for a short window (avoids hammering LAPI for banned IPs)
          cache_set(client_ip, "banned", 30)
          kong.response.set_header("X-CrowdSec-Blocked", "true")
          return kong.response.exit(403, {
            message  = "Access denied — your IP has been blocked by the security system.",
            code     = "DDOS_BLOCKED",
            scenario = decision.scenario or "unknown",
          })
        end
      end
    end

    -- Decisions returned but no ban (e.g., captcha type) — treat as clean
    cache_set(client_ip, "clean", conf.cache_ttl)
    return
  end

  -- Unexpected status — log and fail open
  kong.log.warn(string.format("[crowdsec-bouncer] Unexpected LAPI status %d for ip=%s — failing open", res.status, client_ip))
end

-- ── Header filter: add CrowdSec metadata to response ────────────────────────
function CrowdSecBouncer:header_filter(conf)
  kong.response.set_header("X-DDoS-Protection", "crowdsec-active")
  kong.response.set_header("X-CrowdSec-Version", CrowdSecBouncer.VERSION)
end

return CrowdSecBouncer
