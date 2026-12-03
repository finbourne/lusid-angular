#!/bin/bash

# Generates, builds and (by default) publishes the LUSID SDK for one Angular major version.
# Each supported Angular version has its own workspace folder (angular<version>) holding
# the toolchain for that version; everything else is shared.

set -euo pipefail

# nothing here should wait for input: no Angular CLI analytics prompt, and non-interactive JS tooling
export NG_CLI_ANALYTICS=false
export CI=${CI:-true}

root=$(cd "$(dirname "$0")" && pwd)
service=api

available_versions() {
  for dir in "$root"/angular[0-9]*/; do
    [ -d "$dir" ] && basename "$dir" | sed 's/^angular//'
  done | sort -n | tr '\n' ' '
}

usage() {
  echo "Usage: $0 <angular-version> [options]"
  echo "  <angular-version>          the Angular major version to build for; one of: $(available_versions)"
  echo
  echo "What to do (the default is to generate the client, build the SDK and publish it to npm):"
  echo "  --generate-only            generate the client and stop; build it later with --skip-generate"
  echo "  --skip-generate            build from the previously generated client instead of generating a new one"
  echo "  --no-publish               do not publish: create a local tarball (npm pack) instead"
  echo "  --dry-run                  do not publish: run npm publish --dry-run instead, to show what would be uploaded"
  echo
  echo "Generating:"
  echo "  --swagger <url|file>       the swagger file to generate from (default: the LUSID API on www.lusid.com)"
  echo "  --generator-runner <how>   how to run the openapi-generator-cli: podman (default), image (this script is"
  echo "                             running inside the openapitools/openapi-generator-cli image) or local (the npm package)"
  echo
  echo "Checks:"
  echo "  --expect-version <version> fail unless the generated client has this API version"
  echo
  echo "  -h, --help                 show this help"
  echo
  echo "Environment:"
  echo "  NPM_TOKEN                  when set, the npm access token to publish with (otherwise your npm login is used)"
}

fail_usage() {
  echo "$1" >&2
  echo >&2
  usage >&2
  exit 1
}

# the value of an option that takes one, e.g. --swagger <value>
option_value() {
  if [ $# -lt 2 ] || [ -z "$2" ]; then
    fail_usage "$1 needs a value"
  fi
  echo "$2"
}

ngVersion=""
publish="true"
generate="true"
generate_only="false"
dry_run="false"
expect_version=""
while [ $# -gt 0 ]; do
  case "$1" in
    --no-publish)
      publish="false"
      ;;
    --skip-generate)
      generate="false"
      ;;
    --generate-only)
      generate_only="true"
      ;;
    --dry-run)
      dry_run="true"
      ;;
    --swagger)
      SWAGGER_LOCATION=$(option_value "$@")
      export SWAGGER_LOCATION
      shift
      ;;
    --generator-runner)
      GENERATOR_RUNNER=$(option_value "$@")
      export GENERATOR_RUNNER
      shift
      ;;
    --expect-version)
      expect_version=$(option_value "$@")
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    -*)
      fail_usage "Unknown option: $1"
      ;;
    *)
      if [ -n "$ngVersion" ]; then
        fail_usage "Only one Angular version can be supplied (got '$ngVersion' and '$1')"
      fi
      ngVersion=$1
      ;;
  esac
  shift
done

if [ -z "$ngVersion" ]; then
  fail_usage "An Angular version is required"
fi
if [ $generate_only = "true" ] && [ $generate = "false" ]; then
  fail_usage "--generate-only and --skip-generate cannot be used together"
fi
if [ $dry_run = "true" ] && [ $publish = "false" ]; then
  fail_usage "--dry-run and --no-publish cannot be used together"
fi

workspace=$root/angular$ngVersion
if [[ ! "$ngVersion" =~ ^[0-9]+$ ]] || [ ! -d "$workspace" ]; then
  fail_usage "No workspace for Angular version '$ngVersion' (expected $workspace)"
fi

project_folder=finbourne/lusid-sdk-angular$ngVersion
project_name=@$project_folder
project_dir=$workspace/projects/$project_folder
generated_dir=$project_dir/src/lib/.generated

echo "root: $root"
echo "workspace: $workspace"

if [ $generate = "true" ]; then
  # a relative swagger file is relative to where this script was called from, not to the folder generated in
  if [ -n "${SWAGGER_LOCATION:-}" ] && [[ ! "$SWAGGER_LOCATION" =~ ^https?:// ]] && [ -f "$SWAGGER_LOCATION" ]; then
    SWAGGER_LOCATION=$(cd "$(dirname "$SWAGGER_LOCATION")" && pwd)/$(basename "$SWAGGER_LOCATION")
  fi
  pushd "$project_dir/src/lib"
  echo "generating files for service=${service}; ngVersion=${ngVersion}"
  # a workspace can choose its own generator version / options; without a config the generator script's defaults apply
  generator_config=$project_dir/generator-config.sh
  if [ ! -f "$generator_config" ]; then
    generator_config=""
  fi
  "$root/api-clients/lusid/generate-lusid-client.sh" $service $ngVersion "$generator_config"
  popd
elif [ ! -f "$generated_dir/package.json" ]; then
  echo "--skip-generate supplied, but there is no generated client in $generated_dir" >&2
  exit 1
else
  echo "--skip-generate supplied: using the existing client in $generated_dir"
fi

# the API version that the client was generated from (read without jq, which the generator image does not have)
openapi_version=$(sed -n 's/^ *"version": *"\([^"]*\)".*/\1/p' "$generated_dir/package.json" | head -n 1)
if [ -z "$openapi_version" ]; then
  echo "Could not read the API version from $generated_dir/package.json" >&2
  exit 1
fi
echo "The generated client is for API version '$openapi_version'"
if [ -n "$expect_version" ] && [ "$openapi_version" != "$expect_version" ]; then
  echo "Expected API version '$expect_version' (--expect-version), but the generated client is for '$openapi_version'" >&2
  exit 1
fi

if [ $generate_only = "true" ]; then
  echo "--generate-only supplied: stopping here; build it with: $0 $ngVersion --skip-generate"
  exit 0
fi

# create the library's package.json from the shared template, taking the version from the generated client
package_json=$project_dir/package.json
package_overrides=$project_dir/package-overrides.json
echo "Creating $package_json from package-template.json, setting version to '$openapi_version'"
sed -e "s/{API_VERSION}/$openapi_version/" -e "s/{NG_MAJOR_VERSION}/$ngVersion/g" "$root/package-template.json" > "$package_json"
if [ -f "$package_overrides" ]; then
  echo "  applying $package_overrides"
  merged=$(jq -s '.[0] * .[1]' "$package_json" "$package_overrides")
  echo "$merged" > "$package_json"
fi

# create the README that is shipped in the package from the shared template; a workspace can add sections
# of its own (package-readme-extra.md), which replace the template's {PACKAGE_README_EXTRA} line
package_readme=$project_dir/README.md
package_readme_extra=$project_dir/package-readme-extra.md
echo "Creating $package_readme from package-readme-template.md"
if [ -f "$package_readme_extra" ]; then
  echo "  adding $package_readme_extra"
  insert_extra=(-e "/^{PACKAGE_README_EXTRA}\$/r $package_readme_extra")
else
  insert_extra=()
fi
sed ${insert_extra[@]+"${insert_extra[@]}"} -e '/^{PACKAGE_README_EXTRA}$/d' "$root/package-readme-template.md" \
  | sed -e "s/{API_VERSION}/$openapi_version/g" -e "s/{NG_MAJOR_VERSION}/$ngVersion/g" > "$package_readme"

echo "removing old files"
echo "  rm -rf $workspace/dist/$project_folder/ " && rm -rf "$workspace/dist/$project_folder/"

pushd "$workspace"
echo "Building library: npm ci && npm run build -- $project_name" && npm ci && npm run build -- $project_name
echo "Copying LICENSE.md into dist/$project_folder" && cp "$root/LICENSE.md" dist/$project_folder/
echo

pushd dist/$project_folder

# make sure that what was built is what was generated
dist_version=$(node -p "require('./package.json').version")
if [ "$dist_version" != "$openapi_version" ]; then
  echo "The built package has version '$dist_version', but the generated client is for '$openapi_version'" >&2
  exit 1
fi

if [ $publish = "false" ]; then
  echo "--no-publish supplied: skipping npm publish, creating a local tarball instead"
  tarball=$(npm pack --silent --pack-destination "$workspace/dist")
  echo "  the built package is in $workspace/dist/$project_folder"
  echo "  the tarball is $workspace/dist/$tarball"
  echo "  to use it in an application: npm install $workspace/dist/$tarball"
else
  # With NPM_TOKEN set (a CI job), publish with that token rather than the npm login of whoever runs this.
  # npm replaces ${NPM_TOKEN} in an npmrc with the value of the environment variable when it reads the
  # file, so the token itself is never written to disk or to the output.
  npm_options=()
  if [ -n "${NPM_TOKEN:-}" ]; then
    export NPM_TOKEN
    npmrc=$(mktemp)
    trap 'rm -f "$npmrc"' EXIT
    echo '//registry.npmjs.org/:_authToken=${NPM_TOKEN}' > "$npmrc"
    npm_options=(--userconfig "$npmrc")
    echo "Using the npm access token in NPM_TOKEN"
  fi

  if [ $dry_run = "true" ]; then
    echo "--dry-run supplied: showing what would be published, without uploading anything"
    npm ${npm_options[@]+"${npm_options[@]}"} publish . --access public --dry-run
    echo "dry run complete for $project_name@$dist_version (nothing was uploaded)"
  elif [ "$(npm ${npm_options[@]+"${npm_options[@]}"} view "$project_name@$dist_version" version 2> /dev/null || true)" = "$dist_version" ]; then
    echo "$project_name@$dist_version is already on npm: nothing to publish"
  else
    echo "packaging and publishing the generated code"
    npm ${npm_options[@]+"${npm_options[@]}"} publish . --access public
    echo "published $project_name@$dist_version"
  fi
fi
popd

popd
