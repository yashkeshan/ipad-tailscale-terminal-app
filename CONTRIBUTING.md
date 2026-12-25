# Contributing

Put logic in `Packages/TotominalKit` whenever you can: it is tested on Linux and in the
simulator. The app target should stay thin.

## Running the tests

```
scripts/test-linux.sh
```

This starts a throwaway `sshd` on `127.0.0.1`, runs every package test and stops it. To cover
Tailscale-style sign-in and password sign-in too, build the two test servers and point at them:

```
GOBIN="$PWD/build/bin" go install tailscale.com/cmd/ssh-auth-none-demo@28851d94edfa08fbda26cfd40367f77ee6c33ea1
(cd scripts/password-server && go build -o ../../build/bin/password-server .)
TOTOMINAL_AUTHNONE_BIN="$PWD/build/bin/ssh-auth-none-demo" \
TOTOMINAL_PASSWORD_BIN="$PWD/build/bin/password-server" scripts/test-linux.sh
```

On a Mac, `scripts/ci-simulator.sh` builds the app and runs the UI tests on simulators. It
starts the same throwaway servers on your machine; `scripts/test-servers.sh` shows exactly what
they are. `TOTOMINAL_ONLY=ssh` runs just the SSH UI tests.

## Rules for tests

- Only `echo printf pwd ls cd cat seq stty true false exit uname sleep`, the three read-only
  probes and `git` in a temporary repository may reach a real shell.
- Destructive command strings may only be text given to the pure classifier tests.
- Test servers bind `127.0.0.1`, use keys made during the run, and are stopped by their own PID.
- Never commit keys, passwords or personal data.
- Don't skip, loosen or retry a test to make it pass.

## License of contributions

Contributions are accepted under the [Apache License 2.0](LICENSE), as section 5 of the license
describes. See also the [code of conduct](CODE_OF_CONDUCT.md).
