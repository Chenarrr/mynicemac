# Security

## Reporting a problem

Please do **not** open a public issue. Use
[GitHub's private vulnerability reporting](../../security/advisories/new)
with:

- what can happen, and to whom;
- the steps to see it happen;
- the macOS version and the Nex version (Settings › About).

You get an answer within a week. Once a fix ships, the report is credited
unless you would rather it was not.

## What matters most

| Area | Why |
|---|---|
| Permissions | Nex holds Accessibility, Screen Recording and others; nothing may abuse them |
| The Claude Code bridge | It answers permission requests; only the person may decide them |
| The privileged helpers | Battery Care and Fan Control run small root helpers |
| Passwords and clipboard | Secrets must never be written anywhere unencrypted |
| Updates | An update must be signed by the same developer |

## Supported versions

Only the newest release gets security fixes.
