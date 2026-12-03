## Setup with `provideApi`

`provideApi` is a shorter alternative to the `BASE_PATH` and `Configuration` providers shown in [Setup](#setup). It takes the same options as `Configuration`, with the base URL as `basePath`:

```ts
import { ApplicationConfig } from '@angular/core';
import { provideHttpClient } from '@angular/common/http';
import { provideApi } from '@finbourne/lusid-sdk-angular{NG_MAJOR_VERSION}';

export const appConfig: ApplicationConfig = {
  providers: [
    provideHttpClient(),
    provideApi({
      basePath: 'https://<your-domain>.lusid.com/api',
      credentials: {
        // called for every request, so it can return a refreshed token
        oauth2: () => getAccessToken(),
      },
    }),
  ],
};
```

If your application adds the `Authorization` header with an `HttpInterceptor`, pass just the base URL: `provideApi('https://<your-domain>.lusid.com/api')`.

`provideApi` creates the `Configuration` straight away, outside an injection context. If building it needs `inject()` (for example to get the access token from one of your services), use the `Configuration` provider with `useFactory` from [Setup](#setup) instead.

## Signal-based resources

Each `GET` operation without a request body also has a `<operation>Resource` method (for example `getPortfolioResource`), which returns an Angular [`httpResource`](https://angular.dev/guide/http/http-resource) instead of an `Observable`. The request parameters are supplied by a function; the resource reloads whenever a signal read in that function changes:

```ts
import { Component, inject, input } from '@angular/core';
import { PortfoliosService } from '@finbourne/lusid-sdk-angular{NG_MAJOR_VERSION}';

@Component({
  selector: 'app-portfolio',
  template: `
    @if (portfolio.isLoading()) {
      Loading...
    } @else if (portfolio.error()) {
      The portfolio could not be loaded
    } @else {
      {{ portfolio.value()?.displayName }}
    }
  `,
})
export class PortfolioComponent {
  private readonly portfoliosService = inject(PortfoliosService);

  readonly scope = input<string>();
  readonly code = input<string>();

  protected readonly portfolio = this.portfoliosService.getPortfolioResource(() => {
    const scope = this.scope();
    const code = this.code();
    return scope && code ? { scope, code } : undefined;
  });
}
```

- No request is made while the function returns `undefined`, or while a required parameter is `null` or `undefined`.
- Call the method in an injection context (a field initialiser or constructor, as above), or pass an `injector` in the options.
- The optional second argument (`ApiHttpResourceOptions`) takes a `defaultValue`, which is the resource's value until a response arrives; with it, `value()` is never `undefined`.
- All other operations (`POST`, `PUT`, `PATCH`, `DELETE`, and a `GET` with a request body) only have the `Observable` method.

