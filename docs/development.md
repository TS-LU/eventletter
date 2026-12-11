# Development setup

EventLetter uses the same tool chain as Keila:

- Elixir 1.20 and Erlang/OTP 29 (see `.tool-versions`)
- Node.js 20
- CMake
- PostgreSQL 14 or newer

Quick start:

```sh
git clone https://github.com/TS-LU/eventletter.git
cd eventletter
mix setup        # dependencies, database, JavaScript packages
mix phx.server   # http://localhost:4000
```

Run the checks before opening a pull request:

```sh
mix compile --warnings-as-errors
mix format --check-formatted
mix test
```

To run the app, PostgreSQL and a Mailpit email sink in Docker instead, see
[dev/README.md](../dev/README.md).

Use a local SMTP sink such as [Mailpit](https://mailpit.axllent.org/) for
development. Never use real contact data for testing.

The detailed upstream setup guide, including the dev container, is in
[docs/keila/CONTRIBUTING.md](keila/CONTRIBUTING.md).
