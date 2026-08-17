# Build inputs

These deterministic patch generators reproduce the two customer-managed onboarding scripts from their pinned upstream CAST AI script bodies.

- `build_customer_managed_iam_stage1.mjs` patches the stage-1 connection script.
- `build_customer_managed_iam_legacy.mjs` replaces IAM mutation with validation in the EKS onboarding script.

Each generator reads its upstream script from standard input, verifies the pinned SHA-256 first, and refuses unknown input.

The customer-ready scripts at the repository root are already generated and checksummed. Customers do not need Node.js or these generators to run onboarding.
