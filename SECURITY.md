# Security

Stash keeps clipboard history, which can hold passwords and keys. Please report a security
problem in private, not in a public issue.

Use **Report a vulnerability** on the repository's **Security** tab. Say what you found, how
to reproduce it, and which version or commit you used.

Examples of what counts:

- A secret, or a clip marked private, that Stash writes to disk when it should keep it in memory only.
- A copy from a password manager that Stash records when it should skip it.
- Any way for Stash to send data off the Mac (it should never use the network).
