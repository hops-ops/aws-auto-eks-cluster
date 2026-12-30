# configuration-aws-auto-eks-cluster

Production-ready EKS clusters with Auto Mode enabled, removing the operational overhead of node management while maintaining full control over workload scheduling.

## Why EKS Auto Mode?

**Without EKS Auto Mode:**
- Manual node group management with constant right-sizing decisions
- Complex Karpenter configuration and ongoing maintenance
- Separate control plane and data plane infrastructure concerns
- Multiple IAM roles and policies to manage across components
- Operational burden of scaling, patching, and upgrading nodes

**With EKS Auto Mode:**
- AWS manages compute, networking, storage, and load balancing automatically
- No node group configuration required - AWS handles provisioning
- Built-in Karpenter for intelligent workload scheduling
- Simplified IAM with only two roles (control plane + nodes)
- Focus on workloads instead of infrastructure

## The Journey

### Stage 1: Getting Started (Individual/Small Team)

Minimal configuration for getting a production-ready cluster quickly. Perfect for startups, individual projects, or proof-of-concepts that need a solid foundation.

**Why start here?**
- Get a production-ready cluster in minutes, not days
- KMS encryption enabled by default for secrets at rest
- Private API endpoint with no public exposure
- Sensible defaults for node sizing and scaling

```yaml
apiVersion: aws.hops.ops.com.ai/v1alpha1
kind: AutoEKSCluster
metadata:
  name: my-cluster
  namespace: default
spec:
  clusterName: my-cluster
  region: us-east-1
  accountId: "123456789012"
  version: "1.31"
  subnetIds:
    - subnet-aaaaaaaa
    - subnet-bbbbbbbb
    - subnet-cccccccc
```

This creates:
- EKS cluster with Auto Mode enabled
- IAM roles for control plane and nodes
- KMS key for secrets encryption
- Default NodeClass and NodePool for spot instances

### Stage 2: Growing (Small Org)

Add features as your team grows - custom access entries, tags, and node configuration.

**Why expand?**
- Multiple team members need cluster access
- Cost allocation requires proper tagging
- Workloads need custom node requirements (instance types, architectures)

```yaml
apiVersion: aws.hops.ops.com.ai/v1alpha1
kind: AutoEKSCluster
metadata:
  name: staging
  namespace: platform
spec:
  clusterName: staging
  region: us-west-2
  accountId: "123456789012"
  version: "1.31"
  subnetIds:
    - subnet-private-a
    - subnet-private-b
    - subnet-private-c

  tags:
    environment: staging
    team: platform
    cost-center: engineering

  accessEntries:
    - principalArn: arn:aws:iam::123456789012:role/PlatformAdmins
      accessPolicies:
        - policyArn: arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy
          accessScope:
            type: cluster

  nodeConfig:
    nodeClass:
      ephemeralStorage:
        size: "100Gi"
      tags:
        workload-tier: general
    nodePool:
      # Custom requirements for Graviton support
      requirements:
      - key: karpenter.sh/capacity-type
        operator: In
        values: ["spot"]
      - key: eks.amazonaws.com/instance-category
        operator: In
        values: ["c", "m", "r"]
      - key: eks.amazonaws.com/instance-generation
        operator: Gt
        values: ["6"]
      - key: kubernetes.io/arch
        operator: In
        values: ["amd64", "arm64"]
      - key: kubernetes.io/os
        operator: In
        values: ["linux"]
```

### Stage 3: Enterprise Scale

Full-featured configuration for large organizations with multiple clusters, strict security requirements, and IRSA needs.

**Why this matters at scale?**
- Permissions boundaries for compliance
- OIDC provider for IRSA (IAM Roles for Service Accounts)
- Custom security group rules for network policies
- Multi-architecture support for cost optimization

```yaml
apiVersion: aws.hops.ops.com.ai/v1alpha1
kind: AutoEKSCluster
metadata:
  name: production
  namespace: production
spec:
  clusterName: production
  region: us-east-1
  accountId: "123456789012"
  version: "1.31"
  subnetIds:
    - subnet-prod-a
    - subnet-prod-b
    - subnet-prod-c

  providerConfigRef:
    name: production-aws
    kind: ProviderConfig

  tags:
    environment: production
    compliance: sox
    data-classification: confidential

  permissionsBoundary: arn:aws:iam::123456789012:policy/EKSPermissionsBoundary

  # Enable OIDC for IRSA
  oidc:
    enabled: true

  # Custom security group rules for VPN access
  securityGroupRules:
    enabled: true
    ingress:
      - description: "Allow kubectl from VPN"
        cidrIpv4: "10.100.0.0/16"
        fromPort: 443
        toPort: 443
        ipProtocol: tcp

  accessEntries:
    - principalArn: arn:aws:iam::123456789012:role/ProductionAdmins
      accessPolicies:
        - policyArn: arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy
          accessScope:
            type: cluster
    - principalArn: arn:aws:iam::123456789012:role/DeveloperRole
      kubernetesGroups: ["developers"]
      accessPolicies:
        - policyArn: arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy
          accessScope:
            type: namespace
            namespaces: ["app-team"]

  nodeConfig:
    nodeClass:
      ephemeralStorage:
        size: "200Gi"
        iops: 6000
        throughput: 250
    nodePool:
      # Production: on-demand, larger instances, conservative disruption
      requirements:
      - key: karpenter.sh/capacity-type
        operator: In
        values: ["on-demand"]
      - key: eks.amazonaws.com/instance-category
        operator: In
        values: ["c", "m", "r"]
      - key: eks.amazonaws.com/instance-generation
        operator: Gt
        values: ["6"]
      - key: kubernetes.io/arch
        operator: In
        values: ["amd64", "arm64"]
      - key: kubernetes.io/os
        operator: In
        values: ["linux"]
      disruption:
        consolidationPolicy: WhenEmpty  # Conservative for production
        consolidateAfter: "1h"
        budgets:
          - nodes: "5%"
```

### Stage 4: Import Existing (Optional)

Bring existing EKS cluster resources under management without recreating them.

**Why import?**
- Preserve existing cluster and workloads
- Gradual adoption of infrastructure as code
- No disruption to running applications

```yaml
apiVersion: aws.hops.ops.com.ai/v1alpha1
kind: AutoEKSCluster
metadata:
  name: imported-cluster
  namespace: default
spec:
  clusterName: my-existing-cluster
  region: us-east-1
  accountId: "123456789012"
  version: "1.31"
  subnetIds:
    - subnet-existing-a
    - subnet-existing-b

  # Exclude Delete to safely import without risk of accidental deletion
  managementPolicies:
    - Create
    - Observe
    - Update
    - LateInitialize

  # External names of existing AWS resources to import
  externalName: my-existing-cluster
  iam:
    controlPlaneRole:
      externalName: my-existing-cluster-controlplane
    nodeRole:
      externalName: my-existing-cluster-node
  kms:
    externalName: 12345678-1234-1234-1234-123456789012
  # oidc:
  #   enabled: true
  #   externalName: arn:aws:iam::123456789012:oidc-provider/...

  # Disable node config initially during import
  nodeConfig:
    enabled: false
```

**Import workflow:**
1. Get the external names of your existing resources (cluster name, role names, KMS key ID)
2. Apply the manifest - Crossplane will adopt the resources
3. Once stable, optionally add "Delete" to managementPolicies for full management

#### Observe only, with zero planned change

To prove an existing cluster matches before managing it, import with
`managementPolicies: ["Observe"]` and state what is in AWS today.

**External names.** `externalName` (cluster), `iam.controlPlaneRole.externalName`,
`iam.nodeRole.externalName`, `iam.resourceTaggingPolicy.externalName` (names,
not ARNs), `kms.externalName` (key ID), `kms.alias.externalName`,
`oidc.externalName` (ARN) and `securityGroupRules.ingress[].externalName`
(`sgr-...`). Role policy attachments need no field: the composition always
writes their external name, `<role name>/<policy ARN>`, which is how the
provider identifies them. A role with another name or a path is written with
both wherever its ARN appears.

**`forProvider`.** Each of these resources takes a `forProvider` next to its
external name: the cluster (`spec.forProvider`), `iam.controlPlaneRole`,
`iam.nodeRole`, `iam.resourceTaggingPolicy`, `kms`, `oidc`, each
`securityGroupRules.ingress[]` entry, `iam.nodeRole.accessEntry`, and each
`accessEntries[]` and `addons.additional[]` entry. Each key
replaces the whole value the composition writes for that key, or adds one it
does not write. Leave it out to keep the composition's values.

| To state | Set |
|----------|-----|
| A resource's tags | `<resource>.forProvider.tags`: the complete tag map of that one resource. It replaces `Name`, the `hops.ops.com.ai/*` tags and `spec.tags`. `{}` means no tags |
| Authentication mode, creator admin | `forProvider.accessConfig` (whole block) |
| Encryption resources or key | `forProvider.encryptionConfig` (whole block, including `provider.keyArn`) |
| Endpoint access, subnets | `forProvider.vpcConfig` (whole block) |
| No KMS key of the cluster's own | `kms.enabled: false`: no Key, Alias or `encryptionConfig`. (`encryptionEnabled: false` has no effect: the composition reads it as `true`) |
| Encryption with a key that is not the cluster's own (shared, another account's, without an alias) | `kms.enabled: false` and `forProvider.encryptionConfig`: no Key or Alias, and the cluster is still encrypted with the key stated |
| KMS key description, deletion window | `kms.forProvider.description`, `kms.forProvider.deletionWindowInDays` |
| OIDC client IDs, thumbprints | `oidc.forProvider.clientIdList`, `oidc.forProvider.thumbprintList` |
| Role trust policy, path | `iam.<role>.forProvider.assumeRolePolicy`, `.path` |
| Resource tagging policy document, path | `iam.resourceTaggingPolicy.forProvider.policy`, `.path`; the control plane role has no such policy: `iam.resourceTaggingPolicy.enabled: false` |
| Node access entry type | `iam.nodeRole.accessEntry.forProvider.type` |
| No access entry for the node role, or one without `AmazonEKSAutoNodePolicy` | `iam.nodeRole.accessEntry.enabled: false`: neither the entry nor the policy's association. An entry there is goes in `accessEntries` with `type: EC2` |
| Add-ons | an entry of `addons.additional` each: `name` as EKS knows it, `version`, `configurationValues`, `forProvider`. Their IAM roles are not made here: `forProvider.serviceAccountRoleArn` or `forProvider.podIdentityAssociation`; a role left out is removed once the add-on is managed |
| An access entry's tags | `iam.nodeRole.accessEntry.forProvider.tags`, `accessEntries[].forProvider.tags`. The composition writes none and `spec.tags` does not reach them: tags left out are removed once the entry is managed |

**ClusterAuth.** `ClusterAuth` ignores `managementPolicies`: it writes a
kubeconfig Secret for the cluster as soon as the cluster is observed. Set
`clusterAuth.enabled: false` for an Observe-only import. It defaults to `true`
because a managed cluster switched to `["Observe"]` still needs its kubeconfig.

**What `hops scan` writes.** `kms.enabled: false`, and no other `kms` field, for
a cluster whose `describe-cluster` answer has no `encryptionConfig`.
`iam.resourceTaggingPolicy.enabled: false` for one whose control plane role has
no customer managed policy attached. A cluster made in the console with the
default settings needs both. `kms.enabled: false` with
`forProvider.encryptionConfig` for one encrypted with a key that is not its own;
the key is not imported. `iam.nodeRole.accessEntry.enabled: false` for a node
role without an access entry, or whose entry lacks `AmazonEKSAutoNodePolicy`; the
entry is then one of `accessEntries`. An entry of `addons.additional` for each
add-on. None of these is written for a cluster that does not need it.

See `examples/autoeksclusters/import-observe.yaml`,
`examples/autoeksclusters/import-observe-access-entries.yaml`,
`examples/autoeksclusters/import-observe-console.yaml` and
`examples/autoeksclusters/import-observe-addons.yaml`.

**Not importable yet.** A cluster without a node role (no built-in node pools);
ARNs outside the `aws` partition.

## Using AutoEKSCluster

Reference the cluster's status fields in downstream resources:

```yaml
# Reference the cluster in a Helm Release
apiVersion: helm.crossplane.io/v1beta1
kind: Release
metadata:
  name: my-app
spec:
  providerConfigRef:
    name: production  # Matches the cluster name
  forProvider:
    chart:
      name: my-app
      repository: https://charts.example.com
    namespace: app
```

## Status

| Field | Description |
|-------|-------------|
| `clusterEndpoint` | API server endpoint URL |
| `clusterSecurityGroupId` | Cluster security group ID |
| `oidc` | OIDC provider URL (without https://) |
| `controlPlaneStatus` | Control plane status (e.g., "Available") |
| `encryptionKeyArn` | ARN of the KMS encryption key |
| `nodeRoleArn` | ARN of the node IAM role |
| `controlPlaneRoleArn` | ARN of the control plane IAM role |

## Composed Resources

| Resource | Purpose | Condition |
|----------|---------|-----------|
| `iam.Role` (controlplane) | EKS control plane permissions | Always |
| `iam.Role` (node) | Node instance permissions | Always |
| `iam.Policy` (resource-tagging) | Extra permissions for custom Auto Mode resource tags | When tags are propagated to Auto Mode resources, unless `iam.resourceTaggingPolicy.enabled` is `false` |
| `iam.RolePolicyAttachment` (6x) | AWS managed policy attachments | When roles ready |
| `kms.Key` + `kms.Alias` | Secrets encryption | Unless `kms.enabled` is `false` |
| `eks.Cluster` | EKS cluster with Auto Mode | When IAM/KMS ready |
| `eks.ClusterAuth` | Kubeconfig generation | When cluster ready |
| `eks.AccessEntry` + `AccessPolicyAssociation` | Cluster access | When cluster ready; the node role's unless `iam.nodeRole.accessEntry.enabled` is `false` |
| `eks.Addon` | EKS add-ons | One for each entry of `addons.additional`, once the cluster exists |
| `iam.OpenIDConnectProvider` | IRSA support | When OIDC enabled |
| `ec2.SecurityGroupIngressRule` | Custom ingress rules | When SG rules enabled |
| `kubernetes.Object` (NodeClass) | Karpenter node configuration | When cluster auth ready |
| `kubernetes.Object` (NodePool) | Karpenter workload scheduling | When node config enabled |
| `kubernetes.ProviderConfig` | K8s provider for in-cluster (uses namespace from claim) | When cluster auth ready |
| `helm.ProviderConfig` | Helm provider for in-cluster (uses namespace from claim) | When cluster auth ready |

## Configuration Reference

**Namespace behavior:** The `metadata.namespace` of the claim is automatically used for the kubeconfig secret location. The generated Kubernetes and Helm ProviderConfigs reference this namespace to find the cluster credentials.

| Field | Required | Default | Description |
|-------|----------|---------|-------------|
| `clusterName` | Yes | - | Name of the EKS cluster |
| `region` | Yes | - | AWS region |
| `accountId` | Yes | - | AWS account ID |
| `version` | Yes | - | Kubernetes version (e.g., "1.31") |
| `subnetIds` | Cond. | - | Subnet IDs for cluster. Use this OR `subnetSelector`. |
| `subnetSelector.matchLabels` | Cond. | - | Label selector to find subnets dynamically |
| `subnetSelector.matchControllerRef` | No | `false` | Match subnets with same controller reference |
| `providerConfigRef.name` | No | `default` | AWS ProviderConfig name |
| `providerConfigRef.kind` | No | `ProviderConfig` | Provider config kind |
| `kubernetesProviderConfigRef.name` | No | `default` | Kubernetes ProviderConfig for cluster-specific configs |
| `kubernetesProviderConfigRef.kind` | No | `ProviderConfig` | Kind of the Kubernetes provider config |
| `managementPolicies` | No | `["*"]` | Crossplane management policies |
| `adminRoleArn` | No | - | IAM role ARN to grant cluster-admin access |
| `externalName` | No | - | Existing EKS cluster name to import |
| `iam.controlPlaneRole.externalName` | No | - | Existing control plane IAM role name to import |
| `iam.nodeRole.externalName` | No | - | Existing node IAM role name to import |
| `kms.externalName` | No | - | Existing KMS key ID to import (not ARN) |
| `oidc.externalName` | No | - | Existing OIDC provider ARN to import |
| `kms.enabled` | No | `true` | Encrypt secrets with a KMS key made here. `false` renders no Key, Alias or `encryptionConfig`; a key already composed stays |
| `kms.alias.externalName` | No | `<clusterName>-secrets` | Existing KMS alias to import |
| `iam.resourceTaggingPolicy.externalName` | No | - | Existing resource tagging IAM policy name to import |
| `iam.resourceTaggingPolicy.enabled` | No | `true` | Render the resource tagging IAM policy and its attachment |
| `securityGroupRules.ingress[].externalName` | No | - | Existing security group rule ID (`sgr-...`) to import |
| `forProvider`, `<resource>.forProvider` | No | - | Per-resource overrides: each key replaces the composition's whole value; `tags` is the complete tag map |
| `clusterAuth.enabled` | No | `true` | Render the ClusterAuth (kubeconfig Secret). Set `false` for an Observe-only import |
| `tags` | No | `{hops.ops.com.ai/managed: "true"}` | Additional AWS tags merged with defaults and propagated to Auto Mode resources where supported |
| `labels` | No | `{hops.ops.com.ai/managed: "true"}` | Additional Kubernetes labels merged with defaults |
| `permissionsBoundary` | No | - | IAM permissions boundary ARN |
| `privateAccess` | No | `true` | Enable private API endpoint |
| `publicAccess` | No | `false` | Enable public API endpoint |
| `encryptionEnabled` | No | `true` | Enable KMS secrets encryption |
| `accessEntries` | No | `[]` | Custom cluster access entries |
| `iam.nodeRole.accessEntry.enabled` | No | `true` | Render the node role's access entry and its `AmazonEKSAutoNodePolicy` |
| `addons.additional` | No | `[]` | EKS add-ons, by their name in EKS |
| `securityGroupRules.enabled` | No | `false` | Enable custom SG rules |
| `oidc.enabled` | No | `false` | Create OIDC provider for IRSA |
| `nodeConfig.enabled` | No | `true` | Create NodeClass/NodePool |
| `nodeConfig.nodeClass.name` | No | `hops-default` | NodeClass name |
| `nodeConfig.nodeClass.ephemeralStorage.size` | No | `80Gi` | Ephemeral storage size |
| `nodeConfig.nodeClass.ephemeralStorage.iops` | No | `3000` | Ephemeral storage IOPS |
| `nodeConfig.nodeClass.ephemeralStorage.throughput` | No | `125` | Ephemeral storage throughput (MiB/s) |
| `nodeConfig.nodeClass.tags` | No | `{}` | Additional Auto Mode resource tags merged with `tags` |
| `nodeConfig.nodePool.enabled` | No | `true` | Create the NodePool |
| `nodeConfig.nodePool.name` | No | `hops-spot` | NodePool name |
| `nodeConfig.nodePool.requirements` | No | spot, c/m/r, gen4+, ≥8 GiB memory, ≥2 vCPU, amd64 | Karpenter node requirements |
| `nodeConfig.nodePool.expireAfter` | No | `336h` | Duration after which nodes expire |
| `nodeConfig.nodePool.disruption.consolidationPolicy` | No | `WhenEmptyOrUnderutilized` | Consolidation policy |
| `nodeConfig.nodePool.disruption.consolidateAfter` | No | `30s` | Time before consolidating |
| `nodeConfig.nodePool.disruption.budgets` | No | `[{nodes: "10%"}]` | Disruption budgets |

## Development

```bash
# Render examples
make render:all

# Validate examples
make validate:all

# Run unit tests
make test

# Run E2E tests
make e2e
```

## License

Apache-2.0
