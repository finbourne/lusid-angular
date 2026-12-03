# @finbourne/lusid-sdk-angular{NG_MAJOR_VERSION}

An Angular {NG_MAJOR_VERSION} SDK for the [LUSID](https://www.lusid.com) by FINBOURNE web API.

This package is generated from the LUSID OpenAPI specification. The package version matches the version of the LUSID API it was generated from (this is version {API_VERSION}).

## Installation

```bash
npm install @finbourne/lusid-sdk-angular{NG_MAJOR_VERSION}
```

The package needs `@angular/common`, `@angular/core` (version {NG_MAJOR_VERSION}) and `rxjs` in your application.

## Setup

Every LUSID API has an injectable service (for example `PortfoliosService`, `InstrumentsService`, `TransactionPortfoliosService`). The services are provided in the root injector, so there is no module to import. They need:

- Angular's `HttpClient`
- the base URL of the LUSID API in your LUSID domain
- an access token for the calling user

Provide these in your application configuration:

```ts
import { ApplicationConfig } from '@angular/core';
import { provideHttpClient } from '@angular/common/http';
import { BASE_PATH, Configuration } from '@finbourne/lusid-sdk-angular{NG_MAJOR_VERSION}';

export const appConfig: ApplicationConfig = {
  providers: [
    provideHttpClient(),
    { provide: BASE_PATH, useValue: 'https://<your-domain>.lusid.com/api' },
    {
      provide: Configuration,
      useFactory: () =>
        new Configuration({
          credentials: {
            // called for every request, so it can return a refreshed token
            oauth2: () => getAccessToken(),
          },
        }),
    },
  ],
};
```

`getAccessToken` is whatever your application uses to obtain the user's LUSID access token; it is sent as a `Bearer` token in the `Authorization` header. If your application already adds the header with an `HttpInterceptor`, leave `credentials` out.

If `BASE_PATH` is not provided the services call `https://www.lusid.com/api`.

## Usage

Inject a service and call it. Each operation takes a single request-parameters object and returns an `Observable`:

```ts
import { Component, inject } from '@angular/core';
import { Portfolio, PortfoliosService } from '@finbourne/lusid-sdk-angular{NG_MAJOR_VERSION}';

@Component({
  selector: 'app-portfolio',
  template: `{{ portfolio?.displayName }}`,
})
export class PortfolioComponent {
  private readonly portfoliosService = inject(PortfoliosService);
  protected portfolio?: Portfolio;

  load(scope: string, code: string): void {
    this.portfoliosService
      .getPortfolio({ scope, code })
      .subscribe((portfolio) => (this.portfolio = portfolio));
  }
}
```

To get the full `HttpResponse` (status and headers) rather than just the body, pass `'response'` as the second argument:

```ts
this.portfoliosService.getPortfolio({ scope, code }, 'response').subscribe((response) => {
  console.log(response.status, response.body);
});
```

{PACKAGE_README_EXTRA}
## Notes

- Request and response models are exported as TypeScript interfaces, alongside a `<Operation>RequestParams` interface for each operation (for example `GetPortfolioRequestParams`).
- Dates and date-times are represented as ISO 8601 strings.
- `CustomHttpParameterCodec` is exported for applications that need to supply their own `Configuration.encoder`.

## Further information

- LUSID API documentation: https://www.lusid.com/api/swagger
- LUSID knowledge base: https://support.lusid.com
- Source for this package: https://github.com/finbourne/lusid-angular
