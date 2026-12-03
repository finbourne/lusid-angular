# openapi-generator-cli settings for the Angular 22 SDK; sourced by api-clients/lusid/generate-lusid-client.sh

# 7.25.0 is the first release whose typescript-angular generator knows about Angular 22
generatorVersion=7.28.0

# extra `openapi-generator-cli generate` options, added after the shared ones
#   withHttpResource - also generate httpResource (signal based) variants of the GET operations; needs Angular 20+
generatorOptions=(
  --additional-properties withHttpResource=true
)
