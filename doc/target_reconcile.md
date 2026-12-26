# Target Reconcile (phase 1)

`bin/ds_target_reconcile.sh` answers: which databases should be in Data Safe but are not, and which
registered targets nobody expects any more. It compares the registered targets with an expected set that
you supply. It is read-only: nothing is registered, moved or deleted.

Phase 2 (OCI-native discovery of ADB, DB systems, Exadata and ExaCC databases) is not part of this script.

## Findings

| Finding | Meaning |
| --- | --- |
| missing | expected name, no registered target |
| orphaned | registered target, name not in the expected set |
| moved | expected name registered, but outside the compartment given in the expected set |
| not active | expected and registered, lifecycle state other than ACTIVE (information) |

Names are compared case-insensitively against the target display name. Targets in state DELETED or
DELETING count as not registered. Data Guard: the expected set holds only the primary.

## Expected set

```text
# one name per line, optional second column: compartment OCID the target belongs in
PRODDB01
PRODDB02 ocid1.compartment.oc1..prod
```

- `--expected-file FILE` (`-` reads stdin) or `--expected-list "t1,t2"`
- `moved` needs the second column; without it a name cannot be checked, `--no-move-detection` switches
  the check off
- An empty set is refused: it would report every registered target as orphaned

## Selection

- `--filter REGEX` limits expected and registered names
- `--ignore-file FILE` removes names from the result, one pattern per line, wildcards `*` and `?`, `#` comments

## What the report cannot see

The result covers the targets the OCI identity can read in the scope. OCI does not list compartments without
read permission as an error. A name reported as missing may therefore be registered in a compartment this
identity cannot read. The report prints its scope and this caveat every time, and flags zero visible targets as a
warning. An OCI error such as NotAuthorizedOrNotFound stops the run with exit 2 and no report. Check the policy
(see [OCI IAM Policies](oci-iam-policies.md)) before acting on a list.

## Delete plan

`--plan-delete` appends one `ds_target_delete.sh` command per orphaned target to the report,
`--plan-script FILE` writes them to a script. Every command carries `--dry-run`; the script never deletes by
itself. There is no register plan.

## Examples

```bash
bin/ds_target_reconcile.sh -c ocid1.compartment.oc1..prod --expected-file databases.txt
bin/ds_target_reconcile.sh -A --expected-list "PRODDB01,PRODDB02" -o csv
cat databases.txt | bin/ds_target_reconcile.sh -A --expected-file - --ignore-file ignore.txt
bin/ds_target_reconcile.sh -A --expected-file databases.txt --plan-delete --plan-script orphans.sh
```

Exit codes: 0 report completed (findings are not an error), 1 input error, 2 OCI error.
