#!/bin/bash

set -euo pipefail

service=$1
ngVersion=$2
generatorConfig=${3:-}
useLocalCli="false"
localSwaggerUrl="../../../../../swagger.json"

baseUrl="https://www.lusid.com"
swaggerUrl=$baseUrl/$service/swagger/v0/swagger.json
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

echo "About to generate a client for '$service' from $swaggerUrl for Angular version $ngVersion"
echo "    using generator version $generatorVersion"
if [ -n "$generatorConfig" ]; then
  echo "    using generator config $generatorConfig"
fi
if [ ${#generatorOptions[@]} -gt 0 ]; then
  echo "    using extra generator options: ${generatorOptions[*]}"
fi
echo "    code will be created in $scriptDir/$outputDir"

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
if [ $useLocalCli = "true" ]
then
  if [ $localSwaggerUrl ]; then
    swaggerUrl=$localSwaggerUrl
  fi
  echo "Generating using local openapi-generator-cli; swaggerUrl=${swaggerUrl}"
  echo `pwd`
  openapi-generator-cli version-manager set $generatorVersion
  openapi-generator-cli generate \
        -o $scriptDir/$outputDir \
        -i $swaggerUrl \
        "${generateOptions[@]}"
else
  echo "Generating using podman hosted openapi-generator-cli"
  MSYS_NO_PATHCONV=1 podman run --rm -v $scriptDir:/local \
      openapitools/openapi-generator-cli:v$generatorVersion generate \
        -o /local/$outputDir \
        -i $swaggerUrl \
        "${generateOptions[@]}"
fi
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
