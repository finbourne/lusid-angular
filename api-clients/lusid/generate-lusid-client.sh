#!/bin/bash

set -euo pipefail

if [ $# -lt 2 ]; then
  echo "Usage: $0 <service> <angular-version> [<generator-config>]" >&2
  exit 1
fi

service=$1
ngVersion=$2
generatorConfig=${3:-}

# How the openapi-generator-cli is run (environment variable GENERATOR_RUNNER):
#   podman - (default) in the openapitools/openapi-generator-cli container, using podman
#   image  - directly; for when this script is itself running inside that container image (a CI task, for example)
#   local  - with the openapi-generator-cli npm package, which needs java
generatorRunner=${GENERATOR_RUNNER:-podman}

# Where the swagger file is read from (environment variable SWAGGER_LOCATION): a URL or the path of a local file.
# Defaults to the swagger file of the service on www.lusid.com.
baseUrl="https://www.lusid.com"
swaggerLocation=${SWAGGER_LOCATION:-$baseUrl/$service/swagger/v0/swagger.json}
if [[ ! "$swaggerLocation" =~ ^https?:// ]]; then
  if [ ! -f "$swaggerLocation" ]; then
    echo "The swagger file '$swaggerLocation' does not exist (SWAGGER_LOCATION must be a URL or the path of a file)" >&2
    exit 1
  fi
  swaggerLocation=$(cd "$(dirname "$swaggerLocation")" && pwd)/$(basename "$swaggerLocation")
fi

scriptDir=$(pwd)
outputDir=.generated
useSingleRequestParameter=true # we want this to be true, but that will need some updating to the LUSID website

# Defaults, used when an Angular version has no generator config (or its config does not set them).
# A generator config is a bash file that can set
#   generatorVersion  - the openapi-generator-cli version to generate with
#   generatorOptions  - an array of extra `openapi-generator-cli generate` options, added after the
#                       shared ones below (so an --additional-properties here wins over a shared one)
generatorVersion=7.8.0
generatorOptions=()
if [ -n "$generatorConfig" ]; then
  if [ ! -f "$generatorConfig" ]; then
    echo "Generator config '$generatorConfig' does not exist" >&2
    exit 1
  fi
  source "$generatorConfig"
fi

echo "About to generate a client for '$service' from $swaggerLocation for Angular version $ngVersion"
echo "    using generator version $generatorVersion (runner: $generatorRunner)"
if [ -n "$generatorConfig" ]; then
  echo "    using generator config $generatorConfig"
fi
if [ ${#generatorOptions[@]} -gt 0 ]; then
  echo "    using extra generator options: ${generatorOptions[*]}"
fi
echo "    code will be created in $scriptDir/$outputDir"

# check that the generator can be run, before touching anything
case "$generatorRunner" in
  podman|local)
    ;;
  image)
    if ! command -v docker-entrypoint.sh > /dev/null; then
      echo "GENERATOR_RUNNER=image needs to run inside the openapitools/openapi-generator-cli image (docker-entrypoint.sh was not found)" >&2
      exit 1
    fi
    # the generator version is whatever the image holds, so make sure that it is the one this Angular version needs
    imageGeneratorVersion=$(docker-entrypoint.sh version | tail -n 1)
    if [ "$imageGeneratorVersion" != "$generatorVersion" ]; then
      echo "Angular $ngVersion needs openapi-generator-cli $generatorVersion, but this image holds $imageGeneratorVersion" >&2
      echo "  run it in openapitools/openapi-generator-cli:v$generatorVersion" >&2
      exit 1
    fi
    ;;
  *)
    echo "Unknown GENERATOR_RUNNER '$generatorRunner' (expected podman, image or local)" >&2
    exit 1
    ;;
esac

# remove any existing generated code
rm -rf $scriptDir/$outputDir

# the options shared by every Angular version, followed by the ones for this Angular version
# (the ${array[@]+...} form is needed because bash 3.2 treats an empty array as unset under `set -u`)
generateOptions=(
  -g typescript-angular
  --reserved-words-mappings package=package
  --type-mappings object=any
  --type-mappings Object=any
  --type-mappings DateTime=string
  --additional-properties npmName=@finbourne/lusid-sdk-angular$ngVersion
  --additional-properties supportsES6=true
  --additional-properties useSingleRequestParameter=$useSingleRequestParameter
  --additional-properties ngVersion=$ngVersion
  ${generatorOptions[@]+"${generatorOptions[@]}"}
)

# generate the code
case "$generatorRunner" in
  podman)
    echo "Generating using podman hosted openapi-generator-cli"
    swaggerInput=$swaggerLocation
    swaggerMount=()
    if [[ ! "$swaggerLocation" =~ ^https?:// ]]; then
      # a local swagger file has to be mounted into the container
      swaggerMount=(-v "$(dirname "$swaggerLocation"):/swagger:ro")
      swaggerInput=/swagger/$(basename "$swaggerLocation")
    fi
    MSYS_NO_PATHCONV=1 podman run --rm -v $scriptDir:/local ${swaggerMount[@]+"${swaggerMount[@]}"} \
        openapitools/openapi-generator-cli:v$generatorVersion generate \
          -o /local/$outputDir \
          -i "$swaggerInput" \
          "${generateOptions[@]}"
    ;;
  image)
    echo "Generating using the openapi-generator-cli of the container image this script is running in"
    docker-entrypoint.sh generate \
          -o $scriptDir/$outputDir \
          -i "$swaggerLocation" \
          "${generateOptions[@]}"
    ;;
  local)
    echo "Generating using local openapi-generator-cli"
    openapi-generator-cli version-manager set $generatorVersion
    openapi-generator-cli generate \
          -o $scriptDir/$outputDir \
          -i "$swaggerLocation" \
          "${generateOptions[@]}"
    ;;
esac
echo "Files have been generated"
echo

# Older generators (7.8.0, for example) copy the whole API description from the swagger file into the header
# comment of every generated file: about 28KB, in a couple of thousand files, most of which ends up in the
# published bundle. Remove that line; newer generators do not write it, so this does nothing for them.
echo "Removing the API description from the header comment of the generated files"
find $scriptDir/$outputDir -name '*.ts' -exec perl -0pi -e 's{\A(/\*\*\n \* [^\n]*\n) \* [^\n]+\n}{$1}' {} +
echo

# Handle the issue with the generated model/params.ts exporting a DataType class, which we also generate
if [ -f $scriptDir/$outputDir/index.ts ]; then
  echo "Aliasing the export of generated param.ts from $scriptDir/$outputDir/index.ts (otherwise DataType is declared in 2 places)"
  if [[ "$OSTYPE" == "darwin"* ]]; then
    # macOS
    sed -i "" "s@export \* from './param'@export \* as OpenApi from './param'@" $scriptDir/$outputDir/index.ts
  else
    # Linux/Windows
    sed -i "s@export \* from './param'@export \* as OpenApi from './param'@" $scriptDir/$outputDir/index.ts
  fi
  echo
fi
