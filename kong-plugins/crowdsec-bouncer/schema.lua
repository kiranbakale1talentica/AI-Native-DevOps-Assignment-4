-- CrowdSec Bouncer — Kong Plugin Schema (Phase 13)
-- Defines configurable plugin parameters.

local typedefs = require "kong.db.schema.typedefs"

return {
  name = "crowdsec-bouncer",
  fields = {
    -- Plugin can be scoped to a service, route, or globally
    { consumer = typedefs.no_consumer },
    { protocols = typedefs.protocols_http },
    {
      config = {
        type   = "record",
        fields = {
          -- CrowdSec LAPI base URL (ClusterIP service inside Kubernetes)
          {
            crowdsec_url = {
              type     = "string",
              required = true,
              default  = "http://crowdsec-service.ddos-protection.svc.cluster.local:8080",
              description = "Base URL of the CrowdSec LAPI service",
            }
          },
          -- API key registered with CrowdSec (via cscli bouncers add)
          {
            api_key = {
              type      = "string",
              required  = true,
              default   = "replace-with-real-api-key",
              description = "Bouncer API key to authenticate against CrowdSec LAPI",
            }
          },
          -- Negative result (clean IP) cache TTL in seconds
          {
            cache_ttl = {
              type    = "integer",
              default = 30,
              gt      = 0,
              description = "Seconds to cache 'not banned' verdict in shared memory",
            }
          },
          -- Timeout for LAPI HTTP call in milliseconds
          {
            timeout_ms = {
              type    = "integer",
              default = 500,
              gt      = 0,
              description = "Timeout in milliseconds for CrowdSec LAPI HTTP request",
            }
          },
        }
      }
    }
  }
}
