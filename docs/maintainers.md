# Maintainer checklist

## Repository settings

- [ ] General: description, website, topics `newsletter`, `events`, `rsvp`,
      `elixir`, `phoenix`, `self-hosted`, `keila`
- [ ] General: Wiki off; Issues on; Discussions optional
- [ ] General: allow squash merge and merge commits, no rebase merge;
      delete branches after merge. Keila release merges must use a merge commit,
      otherwise the upstream history is lost.
- [ ] Rules: `main` protected: pull request required, status checks required,
      no force push, no deletion
- [ ] Actions: require approval for workflows from outside contributors
- [ ] Code security: private vulnerability reporting on
- [ ] Code security: Dependabot alerts and security updates on
- [ ] Code security: secret scanning and push protection on (public repository)

## Before making the repository public

- [ ] No personal data, real contacts, server names or credentials in the tree
      or in the history
- [ ] README, NOTICE, LICENSE, SECURITY, CONTRIBUTING present
- [ ] CI green on `main`

## Release

1. Update `CHANGELOG.md`: move `[Unreleased]` to `[x.y.z] - YYYY-MM-DD`,
   name the Keila base version.
2. Update the version in `mix.exs`.
3. Merge, then tag `vx.y.z` on `main`.
4. The release workflow builds and publishes `ghcr.io/ts-lu/eventletter:x.y.z`.
5. Publish the GitHub release with the changelog section.
