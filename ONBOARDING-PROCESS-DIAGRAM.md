# CAST AI EKS onboarding process

This diagram shows the customer-managed IAM onboarding process.

```mermaid
flowchart TD
    A[Platform team<br/>Get tokens and run discovery] --> B[Discovery returns<br/>CAST cluster ID and principal]
    B --> C[Security team<br/>Create and verify IAM resources]
    C --> D[Security team gives role,<br/>policy and profile names<br/>to platform team]
    D --> E[Platform team<br/>Run full onboarding]
    E --> F{Existing IAM<br/>validation passes?}
    F -- No --> G[Stop without changing IAM]
    G --> C
    F -- Yes --> H[Install CAST components<br/>and create node security group]
    H --> I[Validate in Kubernetes<br/>and CAST AI console]
    I --> J[Onboarding complete]

    classDef security fill:#fff3cd,stroke:#9a6700,color:#24292f;
    classDef platform fill:#ddf4ff,stroke:#0969da,color:#24292f;
    classDef stop fill:#ffebe9,stroke:#cf222e,color:#24292f;
    class C,D security;
    class A,B,E,F,H,I,J platform;
    class G stop;
```

## IAM safety boundary

- `security-team-create-iam.sh` is the only supplied script that creates or modifies IAM. Only the AWS security team runs it.
- The platform onboarding scripts use read-only IAM calls to validate the pre-created resources. They do not create, update, attach, detach or delete IAM resources.
- Full onboarding can create or update non-IAM resources, including the CAST EC2 security group, Kubernetes resources, Helm releases and the CAST AI cluster configuration.
- AI Optimizer storage onboarding and OMNI are unsupported and fail closed because they require additional IAM or remote provisioning logic.

## Required handoff values

The platform team sends the security team:

- AWS account ID
- AWS region
- EKS cluster name
- EKS VPC ID
- newly discovered `CASTAI_CLUSTER_ID`
- newly discovered `CASTAI_AWS_PRINCIPAL_ARN`

The security team returns:

- `CASTAI_ROLE_NAME`
- `CASTAI_POLICY_ARN`
- `CASTAI_NODE_ROLE_NAME`
- `CASTAI_INSTANCE_PROFILE_NAME`

`CASTAI_NODE_ROLE_NAME` and `CASTAI_INSTANCE_PROFILE_NAME` must be identical and use `cast-${EKS_CLUSTER_NAME:0:40}-eks-${CASTAI_CLUSTER_ID:0:8}`. This is how CAST resolves its default instance profile. For API-authentication clusters, IAM propagation may require retrying creation of the `EC2_LINUX` access entry; the security-team script retries five times.
