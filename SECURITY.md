# Security and privacy

## Scope

The exporter reads publicly accessible Substack data and writes a local archive. It does not request Substack credentials. Full response captures can include metadata beyond the displayed Note. The archive and settings should be treated as potentially sensitive.

## Reporting a vulnerability

If private vulnerability reporting is enabled on the GitHub repository, use its Security tab to report issues confidentially. Otherwise contact the maintainer through an agreed private channel. Do not include exploit details or personal data in a public issue.

Include the exporter version, affected environment, a redacted description, and a minimal reproducible example using synthetic data where possible. No response time or remediation service level is promised.

## Safe operating practices

- Review generated Markdown before opening untrusted content in a renderer.
- Restrict the archive to a trusted local destination and keep backups.
- Do not bypass access controls or certificate verification.
- Never publish the settings file, real response captures, logs or exported data inadvertently.
- Do not run multiple exporters on the same directory concurrently.
- SHA-256 detects byte differences against a trusted checksum; it does not prove source authenticity.
- Image signature checks are not full malware scanning or image decoding.

The project is experimental; there is no formal security audit or supported-release guarantee.
