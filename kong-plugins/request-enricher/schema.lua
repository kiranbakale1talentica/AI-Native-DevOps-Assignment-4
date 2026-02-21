-- request-enricher/schema.lua
-- Plugin has no configuration parameters — it applies globally as-is.

local typedefs = require "kong.db.schema.typedefs"

return {
  name   = "request-enricher",
  fields = {
    { protocols = typedefs.protocols_http },
    { config = {
        type   = "record",
        fields = {},   -- no user-configurable fields
    }},
  },
}
