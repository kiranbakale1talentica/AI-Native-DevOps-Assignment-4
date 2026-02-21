-- request-enricher/handler.lua
-- Custom Kong plugin: adds structured request logging and enriched response headers
-- Phase 12 — Custom Lua Logic

local RequestEnricher = {}

RequestEnricher.PRIORITY = 900   -- run early in the plugin chain
RequestEnricher.VERSION  = "1.0.0"

-- access phase: runs before proxying to upstream
function RequestEnricher:access(conf)
  -- Structured JSON log entry for every inbound request
  kong.log.info(string.format(
    '[request-enricher] {"method":"%s","path":"%s","client_ip":"%s","host":"%s"}',
    kong.request.get_method(),
    kong.request.get_path(),
    kong.client.get_forwarded_ip(),
    kong.request.get_host()
  ))

  -- Propagate Kong's internal request ID upstream so the microservice can log it
  local req_id = kong.request.get_header("X-Kong-Request-Id")
  if req_id then
    kong.service.request.set_header("X-Platform-Request-Id", req_id)
  end
end

-- header_filter phase: runs after upstream responds, before sending to client
function RequestEnricher:header_filter(conf)
  kong.response.set_header("X-Served-By",           "kong-platform")
  kong.response.set_header("X-Request-Enricher",    "active")
  kong.response.set_header("X-Kong-Plugin-Version", RequestEnricher.VERSION)
end

return RequestEnricher
