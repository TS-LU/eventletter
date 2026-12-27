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
2. Update the version in `mix.exs`, `deploy/.env.example`,
   `deploy/demo/.env.example` and the image tag in `deploy/compose.nas.yaml`, and add upgrade notes to `docs/upgrading.md`.
3. Merge. Releases reach this repository as one commit per version, made from
   the maintainers' development repository, together with the tag `vx.y.z`.
4. The release workflow checks the tag and builds the image for `amd64` and
   `arm64`, each on a runner of that architecture. Each image has to start with a
   database (`ops/smoke-test.sh`). Only then are both published together as
   `ghcr.io/ts-lu/eventletter:x.y.z`, with the GitHub release and its changelog
   section.
5. The image is built only by this workflow in this repository, never from
   another repository. A version that exists is never rebuilt: the workflow
   stops when `ghcr.io/ts-lu/eventletter:x.y.z` already exists. Deploy a
   release only after the workflow has finished.
