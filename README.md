![LUSID_by_Finbourne](./resources/Finbourne_Logo_Teal.svg)

# LUSID Angular SDKs

Generates, builds and publishes the `@finbourne/lusid-sdk-angular<version>` packages: an Angular SDK for the LUSID API, one package per supported Angular major version.

## Layout

| Path | Purpose |
|------|---------|
| `generate-new-sdk.sh` | The single entry point: generates, builds and publishes the SDK for one Angular version |
| `package-template.json` | Shared template for each published package's `package.json` |
| `package-readme-template.md` | Shared template for the `README.md` shipped in each published package (what users of the SDK see on npm) |
| `LICENSE.md` | The MIT licence for this repository; also copied into each published package |
| `api-clients/` | Shared scripts that generate client code from the LUSID swagger files (see its README) |
| `angular<version>/` | One Angular CLI workspace per supported Angular major version (currently `angular18` and `angular22`) |

Each `angular<version>` folder is a self-contained Angular CLI workspace with its own `package.json` and `package-lock.json`, because every Angular major needs its own CLI, compiler and TypeScript versions. Everything that is not tied to a toolchain is shared.

## Building an SDK

```bash
./generate-new-sdk.sh 22
```

This will, for the given Angular version:

1. generate a client for the current LUSID API (from https://www.lusid.com/api) into `angular22/projects/finbourne/lusid-sdk-angular22/src/lib/.generated`
2. create the library's `package.json` and `README.md` from `package-template.json` and `package-readme-template.md`, using the API version reported by the generator
3. run `npm ci`, build the library into `angular22/dist/finbourne/lusid-sdk-angular22` and copy `LICENSE.md` into it
4. publish the package to npm

Options:

- `--no-publish` - generate and build, but do not publish (useful for local testing). Instead, `npm pack` creates a tarball in `angular<version>/dist`, which can be installed into an application with `npm install <path to the .tgz>`
- `--skip-generate` - rebuild from the previously generated client instead of generating a new one
- `--help` - show usage, including the Angular versions available

Generating a client needs `podman` and `jq`.

## Adding an Angular version

1. Create the workspace, using that version of the Angular CLI, from the root of this repository:

   ```bash
   npx @angular/cli@<version> new angular<version> --no-create-application --skip-git
   cd angular<version>
   npx ng generate library @finbourne/lusid-sdk-angular<version>
   ```

2. In `angular<version>/projects/finbourne/lusid-sdk-angular<version>`:
   - delete the generated sample component / service, spec, `README.md` and `package.json`
   - copy `src/public-api.ts`, `src/lib/index.ts` and `src/lib/.gitignore` from an existing workspace
   - if the library builder needs extra `package.json` fields (the `@angular/build:library` builder needs an `exports` entry pointing at the entry file), add a `package-overrides.json`; it is merged over `package-template.json` when the package is built. See `angular22` for an example.

3. Remove the files that are shared at the root of this repository (`.editorconfig`, `.gitignore`, `.vscode`, `README.md`) from the new workspace.

4. Run `./generate-new-sdk.sh <version> --no-publish` and check the package in `angular<version>/dist`.
