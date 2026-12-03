#!/bin/bash -e

# Generates, builds and (by default) publishes the LUSID SDK for one Angular major version.
# Each supported Angular version has its own workspace folder (angular<version>) holding
# the toolchain for that version; everything else is shared.

root=$(cd "$(dirname "$0")" && pwd)
service=api

available_versions() {
  for dir in "$root"/angular[0-9]*/; do
    [ -d "$dir" ] && basename "$dir" | sed 's/^angular//'
  done | sort -n | tr '\n' ' '
}

usage() {
  echo "Usage: $0 <angular-version> [--no-publish] [--skip-generate]"
  echo "  <angular-version>  the Angular major version to build for; one of: $(available_versions)"
  echo "  --no-publish       generate and build the SDK, but create a local tarball (npm pack) instead of publishing it to npm"
  echo "  --skip-generate    build from the previously generated client instead of generating a new one"
  echo "  -h, --help         show this help"
}

ngVersion=""
publish="true"
generate="true"
while [ $# -gt 0 ]; do
  case "$1" in
    --no-publish)
      publish="false"
      ;;
    --skip-generate)
      generate="false"
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    -*)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
    *)
      if [ -n "$ngVersion" ]; then
        echo "Only one Angular version can be supplied (got '$ngVersion' and '$1')" >&2
        usage >&2
        exit 1
      fi
      ngVersion=$1
      ;;
  esac
  shift
done

if [ -z "$ngVersion" ]; then
  echo "An Angular version is required" >&2
  usage >&2
  exit 1
fi

workspace=$root/angular$ngVersion
if [[ ! "$ngVersion" =~ ^[0-9]+$ ]] || [ ! -d "$workspace" ]; then
  echo "No workspace for Angular version '$ngVersion' (expected $workspace)" >&2
  usage >&2
  exit 1
fi

project_folder=finbourne/lusid-sdk-angular$ngVersion
project_name=@$project_folder
project_dir=$workspace/projects/$project_folder
generated_dir=$project_dir/src/lib/.generated

echo "root: $root"
echo "workspace: $workspace"

if [ $generate = "true" ]; then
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

# create the library's package.json from the shared template, taking the version from the generated client
package_json=$project_dir/package.json
package_overrides=$project_dir/package-overrides.json
openapi_version=$(jq -r .version "$generated_dir/package.json")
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
if [ $publish = "true" ]; then
  echo "packaging and publishing the generated code"
  npm publish . --access public
else
  echo "--no-publish supplied: skipping npm publish, creating a local tarball instead"
  tarball=$(npm pack --silent --pack-destination "$workspace/dist")
  echo "  the built package is in $workspace/dist/$project_folder"
  echo "  the tarball is $workspace/dist/$tarball"
  echo "  to use it in an application: npm install $workspace/dist/$tarball"
fi
popd

popd
