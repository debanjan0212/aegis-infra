# Contributing

1. Start a branch from `main`: `feature/<name>` for new work, `fix/<name>` for a fix.
2. Run `make check` before every push.
3. Open a pull request into `main`. Nobody pushes straight to `main`.
4. `ci` and `security` must be green before the merge.

Rules for a change here:

- Every cluster module outputs `name` and `kubeconfig`, and its test checks that. The platform module depends on nothing else.
- A new rule or branch in a module comes with a test in the `.tftest.hcl` file next to it.
- No account id, bucket name, IP range or password in any file. Read them from the environment.
- After changing a provider version, run `make lock` and commit the lock files.
- A shortcut is allowed when it is marked: write `# shortcut:` with what was left out and when to fix it.
