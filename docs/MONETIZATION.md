# Monetization plan

**Status:** proposal. Nothing here is implemented. Prices and limits are
starting assumptions that have not been market-researched or costed.

## What is sold

A hosted service: storage, delivery, dashboard, analytics, rollout control and
team access. The plugin and CLI stay free, because limits inside client code
can be edited out. All paid limits are enforced on the server.

The current release (0.1.0) publishes static files that anyone can host, so a
backend must exist before anything can be charged.

## Plans

| | Free | Starter | Pro | Enterprise |
|---|---|---|---|---|
| Monthly price (USD) | 0 | 19 | 79 | Custom |
| Apps | 1 | 3 | 10 | Unlimited |
| Monthly active devices | 1,000 | 10,000 | 100,000 | Negotiated |
| Storage | 100 MB | 2 GB | 20 GB | Negotiated |
| Channels | stable | stable, beta | Custom | Custom |
| Staged rollout | No | No | Yes | Yes |
| Team members | 1 | 3 | 10 | SSO and roles |
| Analytics history | 7 days | 30 days | 90 days | Custom |

The main meter is **monthly active devices**: unique random device IDs that
check for updates for an organisation in a calendar month. Signing and rollback
are on every plan.

## Enforcement

| Moment | Server checks |
|---|---|
| Creating an app | App count |
| Publishing a patch | API token, payment status, storage, channel |
| Device checking for updates | App's plan and device quota |
| Dashboard actions | Role and plan features |

## Over limit or unpaid

1. Warn at 80% and 100% of a limit.
2. Allow a grace period (suggested: 14 days).
3. Block new publishing.
4. Pause delivery only as a last resort, with notice.

Always:

- Installed patches keep working. A billing problem never breaks an end user's
  app.
- An app that cannot reach the service starts normally.
- Rollback stays available, including on unpaid accounts.

## What must be built

| Part | Scope |
|---|---|
| Backend | Accounts, organisations, apps, scoped API tokens, patch upload |
| Delivery | Check endpoint in front of object storage and a CDN, rate limited |
| Metering | Count device IDs once per month per organisation |
| Billing | Subscriptions and verified, idempotent webhooks |
| Dashboard | Usage, releases, rollback, billing, team |
| CLI | `airpatch login`, upload to the service |
| Client | Send a resettable random ID with each check |

Developers keep their private signing keys. The service stores only signed
patches, so a server breach cannot forge one.

Payment providers to compare: Stripe, Paddle, Lemon Squeezy. Check country
support, fees, and who handles sales tax before choosing.

## Order of work

Each step starts only when the one before meets its exit condition.

| Step | Work | Exit condition |
|---|---|---|
| 0 | Interview Flutter developers | Enough say they would pay for content and remote UI updates (set the number first) |
| 1 | Close gaps: physical devices, patch expiry, security review | No open critical or high findings |
| 2 | Add remote UI | Screens update on real Android and iOS devices |
| 3 | Free hosted beta | Real cost per 1,000 active devices is known |
| 4 | Metering, billing, limits | Limit and non-payment behaviour is tested |
| 5 | Pro and Enterprise features | Requested by paying customers |

## Risks

- **Competition:** Shorebird already pushes Dart code to mobile; AirPatch does
  not. Candidate angles: simplicity, self-hosting, price, web and mobile in one
  place. None is validated.
- **Operations:** hosting brings uptime, abuse handling, privacy and terms of
  service obligations.
- **Self-hosting:** the static format lets users host for free. Sell
  convenience, or offer a paid self-hosted licence.
- **Licensing:** choose licences for the client and server before publishing
  any code.

## Open decisions

- Hosted only, or also a paid self-hosted edition?
- Open source licence for the plugin and CLI?
- Block delivery at the device quota, or bill overage?
- Final name, after checking pub.dev and trademarks.

## Privacy

Collect only app ID, release, platform, patch number, outcome and the random
device ID. Publish this so customers can complete store privacy disclosures.
See [SECURITY.md](SECURITY.md).
