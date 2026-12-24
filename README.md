# GarageSaathi

**Workshop management for independent garages in India**

A customer brings in a car for repairs, adds a wash and pays part of the bill by UPI. The next shift needs to know which work is finished, what remains on credit (udhar) and when to call the customer. GarageSaathi brings those records together for service advisers, technicians and cashiers.

## Try a first workflow

Open a repair order, add an inspection and reserve parts. Record the wash separately, then compare the outstanding balance with the customer’s payment history. The Worker API stores rupees in integer paise and calculates business dates in Indian Standard Time.

## Getting started

Use Node.js 24 for the local Cloudflare Worker. The Flutter client starts with synthetic data when the local configuration has no API override.

~~~text
cd api
npm ci
npm run typecheck
npm test
~~~

For a disposable local database, copy `.dev.vars.example` to `.dev.vars` in `api`, run `npm run db:migrate:local`, `npm run db:seed:local` and `npm run dev`. Check `http://127.0.0.1:8787/health`. In a second terminal enter `app`, run `flutter pub get` and `flutter test`. Keep development authentication on loopback. Configure hosted environments separately.

## Where to look

| Path | What you’ll find |
| --- | --- |
| [app/lib/features](app/lib/features) | Service, stock, wash and cash flows |
| [api/src](api/src) | Worker routes and business rules |
| [api/migrations](api/migrations) | D1 schema changes |
| [app/test](app/test) | Customer and staff journeys |

## A useful first contribution

Retry a partial payment and verify that neither the balance nor the parts count changes twice.

See the [contribution guide](CONTRIBUTING.md) for checks and the [security policy](SECURITY.md) for confidential reports.

## License and attribution

Original code is available under the [MIT license](LICENSE). Existing licenses and copyright notices remain in effect. Names, logos, footage and other creative assets require separate permission.

Inter has its own OFL in `app/assets/fonts`. The release uses Inter in place of the separately licensed General Sans font.
