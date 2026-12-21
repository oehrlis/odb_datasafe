# Security Policy

`odb_datasafe` is an independent open-source project. It is **not an Oracle product** and Oracle provides no
support for it.

## Supported versions

Security fixes go into the latest release (see [Releases](https://github.com/oehrlis/odb_datasafe/releases)).
Older versions are not patched - please upgrade.

## Reporting a vulnerability

Please do **not** open a public issue for a vulnerability.

Report it privately through GitHub: **Security** tab of this repository, **Report a vulnerability**
([private advisory](https://github.com/oehrlis/odb_datasafe/security/advisories/new)).

Include the affected script and version, the steps to reproduce, and the impact you see. Never include real
credentials, OCIDs of production tenancies or customer data.

You get an acknowledgement within a few working days. This is a one-maintainer project: fixes are best effort,
without a guaranteed response time.

## Scope and handling of secrets

- The scripts call the OCI CLI with the permissions of the profile you configure. Review
  [`doc/oci-iam-policies.md`](doc/oci-iam-policies.md) and grant least privilege.
- Passwords for Data Safe users are read from files (`--secret-file`) or the environment, never from the
  repository. Keep such files out of version control.
- Use `--dry-run` before any change, and test against a non-production compartment first.

Vulnerabilities in Oracle Data Safe, the OCI CLI or the Oracle Database itself belong to Oracle:
see [Oracle security vulnerability reporting](https://www.oracle.com/corporate/security-practices/assurance/vulnerability/reporting.html).
