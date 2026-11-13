# Workspace instructions

This workspace contains the official Double Commander source from
https://github.com/doublecmd/doublecmd.git. The local development target is
Windows 11 x64 (`x86_64-win64`) using Lazarus and Free Pascal. See
`PROJECT_SETUP.md` for the imported revision and build prerequisites.

## Git checkpoints for every revision

- Before changing files, inspect `git status` and the existing diff. Preserve
  user changes and keep unrelated work out of the revision.
- After every completed, coherent revision, run appropriate validation, review
  the diff, and create a descriptive local Git commit containing that revision.
  The user has explicitly requested versioning and checkpoints for every revision.
- Tag each revision commit with the next unused increasing checkpoint number:
  `checkpoint/NNNN-short-description`. The initial tags are
  `checkpoint/0000-upstream` and `checkpoint/0001-workspace-setup`.
- Preserve checkpoint commits and tags. Create new commits for corrections;
  do not amend, overwrite, or rewrite existing checkpoints.
- Stage the specific files belonging to the revision. Keep generated binaries,
  local tool installations, credentials, and unrelated user files out of Git.
- Use the configured Git author identity. If none is configured, use
  `git -c user.name=Codex -c user.email=codex@localhost commit ...` for automated
  checkpoint commits, without changing the user's global Git configuration.
- Work on `work/windows-x64` unless the task calls for another branch. Keep
  `origin` pointing to the official repository. Remote publishing requires a
  user request.
- At handoff, report the revision commit, checkpoint tag, validation performed,
  and any incomplete build or test checks.
