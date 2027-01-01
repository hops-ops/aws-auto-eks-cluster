import models.io.upbound.dev.meta.v1alpha1 as metav1alpha1

# Importing an existing EKS Auto Mode cluster with managementPolicies
# ["Observe"] must plan no change:
#   - every RolePolicyAttachment carries the external name the provider
#     identifies it by, <role name in AWS>/<policy ARN>;
#   - a forProvider stated for one resource replaces what the composition
#     writes, key by key (tags: the whole tag map of that one resource);
#   - no kubeconfig Secret is written when clusterAuth.enabled is false.
#
# assertResources compares maps as subsets, so every exact tag map is
# asserted together with its size: "(length(tags))".

_iam = "iam.aws.m.upbound.io/v1beta1"
_eks = "eks.aws.m.upbound.io/v1beta1"
_kms = "kms.aws.m.upbound.io/v1beta1"
_ready = [{type = "Ready", status = "True", reason = "Available"}]
_key_arn = "arn:aws:kms:us-east-1:123456789012:key/12345678-1234-1234-1234-123456789012"

# Tag keys and values YAML would read as something else if written unquoted.
_odd_tags = {
    "aws:cloudformation:stack-name" = "eksctl-prod/cluster: 1"
    "team/owner" = "platform team"
    "cost center" = "123"
    "enabled" = "true"
    "empty" = ""
    "null" = "null"
    "version" = "1.30"
    "note" = "a: b #c, {d} [e] 'f' \"g\""
    "yes" = "no"
}

_stamped = lambda name: str -> {str:str} {
    {
        Name = name
        team = "platform"
        "hops.ops.com.ai/managed" = "true"
        "hops.ops.com.ai/autoekscluster" = "legacy"
    }
}

_observed = lambda apiVersion: str, kind: str, name: str, resource: str, atProvider: {str:} -> any {
    {
        apiVersion = apiVersion
        kind = kind
        metadata = {
            name = name
            annotations = {
                "crossplane.io/composition-resource-name" = resource
                "gotemplating.fn.crossplane.io/composition-resource-name" = resource
            }
        }
        status = {conditions = _ready, atProvider = atProvider}
    }
}

_cp_role = _observed(_iam, "Role", "legacy-controlplane", "iam-role-controlplane", {
    arn = "arn:aws:iam::123456789012:role/legacy-controlplane"
    id = "legacy-controlplane"
})
_node_role = _observed(_iam, "Role", "legacy-node", "iam-role-node", {
    arn = "arn:aws:iam::123456789012:role/legacy-node"
    id = "legacy-node"
})
_key = _observed(_kms, "Key", "legacy-secrets", "kms-key", {
    arn = _key_arn
    keyId = "12345678-1234-1234-1234-123456789012"
})
_cluster = _observed(_eks, "Cluster", "legacy", "cluster", {
    endpoint = "https://EXAMPLE.gr7.us-east-1.eks.amazonaws.com"
    identity = [{oidc = [{issuer = "https://oidc.eks.us-east-1.amazonaws.com/id/EXAMPLE"}]}]
    vpcConfig = {
        clusterSecurityGroupId = "sg-0123456789abcdef0"
        subnetIds = ["subnet-aaa", "subnet-bbb"]
    }
})
_all_observed = [_cp_role, _node_role, _key, _cluster]
_node_access_observed = [
    _observed(_eks, "AccessEntry", "legacy-node-access", "access-entry-node", {})
    _observed(_eks, "AccessPolicyAssociation", "legacy-node-access-policy", "access-policy-node", {})
]

_test = lambda name: str, overrides: {str:}, observed: [any], assertions: [any] -> any {
    metav1alpha1.CompositionTest {
        metadata.name = name
        spec = {
            compositionPath = "apis/autoeksclusters/composition.yaml"
            xrdPath = "apis/autoeksclusters/definition.yaml"
            timeoutSeconds = 120
            validate = False
            xr = {
                apiVersion = "aws.hops.ops.com.ai/v1alpha1"
                kind = "AutoEKSCluster"
                metadata.name = "legacy"
                spec = {
                    clusterName = "legacy"
                    region = "us-east-1"
                    accountId = "123456789012"
                    version = "1.33"
                    subnetIds = ["subnet-aaa", "subnet-bbb"]
                    tags = {team = "platform"}
                } | overrides
            }
            observedResources = observed
            assertResources = assertions
        }
    }
}

_attachment = lambda name: str, externalName: str -> any {
    {
        apiVersion = _iam
        kind = "RolePolicyAttachment"
        metadata = {
            name = "legacy-${name}"
            annotations = {"crossplane.io/external-name" = externalName}
        }
        spec.managementPolicies = ["Observe"]
    }
}

_exact_tags = lambda apiVersion: str, kind: str, name: str, tags: {str:str} -> any {
    {
        apiVersion = apiVersion
        kind = kind
        metadata.name = name
        spec.forProvider = {
            tags = tags
            "(length(tags))" = len(tags)
        }
    }
}

_no_external_name = {"(contains(keys(@), 'crossplane.io/external-name'))" = False}

# How many resources of each kind the XR composes: what is absent shows here.
_composed = lambda counts: {str:int} -> any {
    {
        apiVersion = "aws.hops.ops.com.ai/v1alpha1"
        kind = "AutoEKSCluster"
        metadata.name = "legacy"
        spec.crossplane = {"(length(resourceRefs[?kind == '${kind}']))" = count for kind, count in counts}
    }
}

_cluster_encryption = lambda encrypted: bool -> any {
    {
        apiVersion = _eks
        kind = "Cluster"
        metadata.name = "legacy"
        spec.forProvider = {"(contains(keys(@), 'encryptionConfig'))" = encrypted}
    }
}

_cp = "eksctl-legacy-cluster-ServiceRole-1A2B3C"
_node = "legacy-auto-nodes"
_aws_managed = "arn:aws:iam::aws:policy"

_ingress = {
    description = "Allow VPN"
    ipProtocol = "tcp"
    fromPort = 443
    toPort = 443
    cidrIpv4 = "10.0.0.0/8"
}

_items = [
    # Adopted roles and policy keep their names in AWS: the attachments are
    # found by them. AWS managed policies and a customer managed policy with a
    # path.
    _test("import-attachment-external-names", {
        managementPolicies = ["Observe"]
        iam = {
            controlPlaneRole.externalName = _cp
            nodeRole.externalName = _node
            resourceTaggingPolicy = {
                externalName = "LegacyResourceTagging"
                forProvider.path = "/eks/"
            }
        }
    }, [_cp_role], [
        _attachment("cp-block-storage", "${_cp}/${_aws_managed}/AmazonEKSBlockStoragePolicy")
        _attachment("cp-cluster", "${_cp}/${_aws_managed}/AmazonEKSClusterPolicy")
        _attachment("cp-compute", "${_cp}/${_aws_managed}/AmazonEKSComputePolicy")
        _attachment("cp-lb", "${_cp}/${_aws_managed}/AmazonEKSLoadBalancingPolicy")
        _attachment("cp-network", "${_cp}/${_aws_managed}/AmazonEKSNetworkingPolicy")
        _attachment("cp-resource-tagging", "${_cp}/arn:aws:iam::123456789012:policy/eks/LegacyResourceTagging")
        _attachment("node-ecr", "${_node}/${_aws_managed}/AmazonEC2ContainerRegistryPullOnly")
        _attachment("node-worker", "${_node}/${_aws_managed}/AmazonEKSWorkerNodeMinimalPolicy")
        {
            apiVersion = _iam
            kind = "Policy"
            metadata = {
                name = "legacy-resource-tagging"
                annotations = {"crossplane.io/external-name" = "LegacyResourceTagging"}
            }
            spec.forProvider.path = "/eks/"
        }
    ])

    # Without external names the roles and policy are named after the managed
    # resources, and so are the attachments.
    _test("attachment-external-names-default-names", {
        managementPolicies = ["Observe"]
    }, [_cp_role], [
        _attachment("cp-cluster", "legacy-controlplane/${_aws_managed}/AmazonEKSClusterPolicy")
        _attachment("cp-resource-tagging", "legacy-controlplane/arn:aws:iam::123456789012:policy/legacy-resource-tagging")
        _attachment("node-worker", "legacy-node/${_aws_managed}/AmazonEKSWorkerNodeMinimalPolicy")
    ])

    # A node role with another name and a path: its ARN is written with both
    # wherever the composition computes it.
    _test("import-node-role-arn-follows-name-and-path", {
        managementPolicies = ["Observe"]
        iam.nodeRole = {externalName = _node, forProvider.path = "/eks/"}
    }, _all_observed, [
        {
            apiVersion = _eks
            kind = "Cluster"
            metadata.name = "legacy"
            spec.forProvider.computeConfig.nodeRoleArn = "arn:aws:iam::123456789012:role/eks/legacy-auto-nodes"
        }
        {
            apiVersion = _eks
            kind = "AccessPolicyAssociation"
            metadata.name = "legacy-node-policy"
            spec.forProvider.principalArn = "arn:aws:iam::123456789012:role/eks/legacy-auto-nodes"
        }
        {
            apiVersion = _iam
            kind = "Role"
            metadata.name = "legacy-node"
            spec.forProvider.path = "/eks/"
        }
    ])

    # forProvider.tags is the whole tag map of that one resource: nothing the
    # composition stamps survives, and odd strings arrive intact.
    _test("import-tags-replace-stamped-tags", {
        managementPolicies = ["Observe"]
        externalName = "legacy"
        forProvider.tags = _odd_tags
        iam = {
            controlPlaneRole.forProvider.tags = _odd_tags
            nodeRole.forProvider.tags = {}
            resourceTaggingPolicy.forProvider.tags = {Owner = "data"}
        }
        kms.forProvider.tags = {}
        oidc = {enabled = True, forProvider.tags = {}}
        securityGroupRules = {
            enabled = True
            ingress = [_ingress | {externalName = "sgr-0123456789abcdef0", forProvider.tags = _odd_tags}]
        }
    }, _all_observed, [
        _exact_tags(_eks, "Cluster", "legacy", _odd_tags)
        _exact_tags(_iam, "Role", "legacy-controlplane", _odd_tags)
        _exact_tags(_iam, "Role", "legacy-node", {})
        _exact_tags(_iam, "Policy", "legacy-resource-tagging", {Owner = "data"})
        _exact_tags(_kms, "Key", "legacy-secrets", {})
        _exact_tags(_iam, "OpenIDConnectProvider", "legacy", {})
        _exact_tags("ec2.aws.m.upbound.io/v1beta1", "SecurityGroupIngressRule", "legacy-sg-rule-0", _odd_tags)
        {
            apiVersion = "ec2.aws.m.upbound.io/v1beta1"
            kind = "SecurityGroupIngressRule"
            metadata = {
                name = "legacy-sg-rule-0"
                annotations = {"crossplane.io/external-name" = "sgr-0123456789abcdef0"}
            }
        }
    ])

    # No forProvider: exactly the tags the composition has always written.
    _test("tags-absent-unchanged", {
        oidc.enabled = True
        securityGroupRules = {enabled = True, ingress = [_ingress]}
    }, _all_observed, [
        _exact_tags(_eks, "Cluster", "legacy", _stamped("legacy"))
        _exact_tags(_iam, "Role", "legacy-controlplane", _stamped("legacy-controlplane"))
        _exact_tags(_iam, "Role", "legacy-node", _stamped("legacy-node"))
        _exact_tags(_iam, "Policy", "legacy-resource-tagging", _stamped("legacy-resource-tagging"))
        _exact_tags(_kms, "Key", "legacy-secrets", _stamped("legacy-secrets"))
        _exact_tags(_iam, "OpenIDConnectProvider", "legacy", _stamped("legacy"))
        _exact_tags("ec2.aws.m.upbound.io/v1beta1", "SecurityGroupIngressRule", "legacy-sg-rule-0", _stamped("legacy-sg-rule-0"))
    ])

    # Values the composition fixes, stated by an import.
    _test("import-fixed-values-stated", {
        managementPolicies = ["Observe"]
        forProvider = {
            accessConfig = {
                authenticationMode = "API_AND_CONFIG_MAP"
                bootstrapClusterCreatorAdminPermissions = False
            }
            encryptionConfig = {
                provider.keyArn = _key_arn
                resources = ["secrets"]
            }
        }
        kms = {
            forProvider = {
                description = "legacy: secrets"
                deletionWindowInDays = 30
            }
            alias.externalName = "alias/eks/legacy"
        }
        iam = {
            controlPlaneRole.forProvider.assumeRolePolicy = """{"Version":"2012-10-17","Statement":[]}"""
            nodeRole.accessEntry.forProvider.type = "EC2_LINUX"
            resourceTaggingPolicy.forProvider.policy = """{"Version":"2012-10-17","Statement":[]}"""
        }
        oidc = {
            enabled = True
            forProvider = {
                clientIdList = ["sts.amazonaws.com", "legacy"]
                thumbprintList = ["06b25927c42a721631c1efd9431e648fa62e1e39"]
            }
        }
    }, _all_observed, [
        {
            apiVersion = _eks
            kind = "Cluster"
            metadata.name = "legacy"
            spec.forProvider = {
                accessConfig = {
                    authenticationMode = "API_AND_CONFIG_MAP"
                    bootstrapClusterCreatorAdminPermissions = False
                }
                encryptionConfig = {provider.keyArn = _key_arn, resources = ["secrets"]}
            }
        }
        {
            apiVersion = _kms
            kind = "Key"
            metadata.name = "legacy-secrets"
            spec.forProvider = {description = "legacy: secrets", deletionWindowInDays = 30}
        }
        {
            apiVersion = _kms
            kind = "Alias"
            metadata = {
                name = "legacy-secrets"
                annotations = {"crossplane.io/external-name" = "alias/eks/legacy"}
            }
        }
        {
            apiVersion = _iam
            kind = "Role"
            metadata.name = "legacy-controlplane"
            spec.forProvider.assumeRolePolicy = """{"Version":"2012-10-17","Statement":[]}"""
        }
        {
            apiVersion = _iam
            kind = "Policy"
            metadata.name = "legacy-resource-tagging"
            spec.forProvider.policy = """{"Version":"2012-10-17","Statement":[]}"""
        }
        {
            apiVersion = _eks
            kind = "AccessEntry"
            metadata.name = "legacy-node-access"
            spec.forProvider.type = "EC2_LINUX"
        }
        {
            apiVersion = _iam
            kind = "OpenIDConnectProvider"
            metadata.name = "legacy"
            spec.forProvider = {
                clientIdList = ["sts.amazonaws.com", "legacy"]
                "(length(clientIdList))" = 2
                thumbprintList = ["06b25927c42a721631c1efd9431e648fa62e1e39"]
                "(length(thumbprintList))" = 1
            }
        }
    ])

    # Nothing stated: the values the composition has always written.
    _test("fixed-values-absent-unchanged", {
        oidc.enabled = True
    }, _all_observed, [
        {
            apiVersion = _eks
            kind = "Cluster"
            metadata.name = "legacy"
            spec.forProvider = {
                accessConfig = {
                    authenticationMode = "API"
                    bootstrapClusterCreatorAdminPermissions = True
                }
                computeConfig.nodeRoleArn = "arn:aws:iam::123456789012:role/legacy-node"
                encryptionConfig = {provider.keyArn = _key_arn, resources = ["secrets"]}
            }
        }
        {
            apiVersion = _kms
            kind = "Key"
            metadata.name = "legacy-secrets"
            spec.forProvider = {
                description = "Encryption key for EKS secrets in cluster legacy"
                deletionWindowInDays = 7
            }
        }
        {
            apiVersion = _kms
            kind = "Alias"
            metadata = {name = "legacy-secrets", annotations = _no_external_name}
        }
        {
            apiVersion = _iam
            kind = "Policy"
            metadata = {name = "legacy-resource-tagging", annotations = _no_external_name}
        }
        {
            apiVersion = _eks
            kind = "AccessEntry"
            metadata.name = "legacy-node-access"
            spec.forProvider.type = "EC2"
        }
        {
            apiVersion = _eks
            kind = "AccessPolicyAssociation"
            metadata.name = "legacy-node-policy"
            spec.forProvider.principalArn = "arn:aws:iam::123456789012:role/legacy-node"
        }
        {
            apiVersion = _iam
            kind = "OpenIDConnectProvider"
            metadata.name = "legacy"
            spec.forProvider = {
                clientIdList = ["sts.amazonaws.com"]
                thumbprintList = ["9e99a48a9960b14926bb7f3b02e22da2b0ab7280"]
            }
        }
        # The ClusterAuth is rendered unless switched off.
        {
            apiVersion = _eks
            kind = "ClusterAuth"
            metadata.name = "legacy"
        }
    ])

    # An Observe-only import switches the ClusterAuth off: no kubeconfig
    # Secret is written for a cluster that is only being observed.
    _test("import-cluster-auth-disabled", {
        managementPolicies = ["Observe"]
        clusterAuth.enabled = False
    }, _all_observed, [
        {
            apiVersion = _eks
            kind = "Cluster"
            metadata.name = "legacy"
        }
        {
            apiVersion = "aws.hops.ops.com.ai/v1alpha1"
            kind = "AutoEKSCluster"
            metadata.name = "legacy"
            spec.crossplane = {
                "(length(resourceRefs[?kind == 'ClusterAuth']))" = 0
                "(length(resourceRefs[?kind == 'Cluster']))" = 1
            }
        }
    ])

    # accessEntries[].forProvider adds what the composition does not write,
    # or replaces what it does; its tags are that entry's whole tag map, which
    # spec.tags never reaches. The entry without one gets what it always has.
    _test("import-access-entry-forprovider", {
        managementPolicies = ["Observe"]
        accessEntries = [
            {principalArn = "arn:aws:iam::123456789012:role/Tagged", forProvider = {tags = _odd_tags, type = "HYBRID_LINUX"}}
            {principalArn = "arn:aws:iam::123456789012:role/Plain", kubernetesGroups = ["viewers"]}
        ]
    }, _all_observed, [
        _exact_tags(_eks, "AccessEntry", "legacy-custom-0", _odd_tags)
        {
            apiVersion = _eks
            kind = "AccessEntry"
            metadata.name = "legacy-custom-0"
            spec.forProvider = {
                principalArn = "arn:aws:iam::123456789012:role/Tagged"
                type = "HYBRID_LINUX"
            }
        }
        {
            apiVersion = _eks
            kind = "AccessEntry"
            metadata.name = "legacy-custom-1"
            spec.forProvider = {
                "(sort(keys(@)))" = ["clusterName", "kubernetesGroups", "principalArn", "region", "type"]
                principalArn = "arn:aws:iam::123456789012:role/Plain"
                type = "STANDARD"
            }
        }
    ])

    # A cluster made in the console: its secrets are not encrypted with a KMS
    # key of its own, and its role has only the policies AWS manages. Neither
    # the key nor the policy is rendered, and no encryptionConfig is stated.
    # The cluster does not wait for a key.
    _test("import-without-key-and-tagging-policy", {
        managementPolicies = ["Observe"]
        kms.enabled = False
        iam.resourceTaggingPolicy.enabled = False
    }, [_cp_role, _node_role, _cluster], [
        _cluster_encryption(False)
        _composed({Key = 0, Alias = 0, Policy = 0, RolePolicyAttachment = 7, Cluster = 1, AccessEntry = 1})
    ])

    # Each switch is its own.
    _test("import-without-key", {
        managementPolicies = ["Observe"]
        kms.enabled = False
    }, [_cp_role, _node_role, _cluster], [
        _cluster_encryption(False)
        _composed({Key = 0, Alias = 0, Policy = 1, RolePolicyAttachment = 8})
    ])
    _test("import-without-tagging-policy", {
        managementPolicies = ["Observe"]
        iam.resourceTaggingPolicy.enabled = False
    }, _all_observed, [
        _cluster_encryption(True)
        _composed({Key = 1, Alias = 1, Policy = 0, RolePolicyAttachment = 7})
    ])

    # EKS cannot stop encrypting a cluster's secrets: turning the key off once
    # it is composed must not drop it, which would schedule its deletion.
    _test("a-composed-key-stays", {
        kms.enabled = False
    }, _all_observed, [
        _cluster_encryption(True)
        _composed({Key = 1, Alias = 1})
    ])

    # Said out loud, true is the default; and encryptionEnabled false renders
    # what it always has, a key.
    _test("enabled-true-is-the-default", {
        kms.enabled = True
        iam.resourceTaggingPolicy.enabled = True
    }, _all_observed, [
        _cluster_encryption(True)
        _composed({Key = 1, Alias = 1, Policy = 1, RolePolicyAttachment = 8})
    ])
    _test("encryption-enabled-false-is-unchanged", {
        encryptionEnabled = False
    }, _all_observed, [
        _cluster_encryption(True)
        _composed({Key = 1, Alias = 1})
    ])

    # Add-ons, by their name in EKS. Auto Mode has none of its own, so any
    # name is taken; one Kubernetes would refuse is only changed in the name of
    # the managed resource. forProvider replaces what is written, key by key.
    _test("import-additional-addons", {
        managementPolicies = ["Observe"]
        addons.additional = [
            {
                name = "amazon-cloudwatch-observability"
                version = "v4.1.0-eksbuild.1"
                configurationValues = """{"containerLogs":{"enabled":false}}"""
                forProvider = {
                    tags = _odd_tags
                    resolveConflictsOnCreate = "NONE"
                    podIdentityAssociation = [{roleArn = "arn:aws:iam::123456789012:role/agent", serviceAccount = "cloudwatch-agent"}]
                }
            }
            {name = "stormforge_optimize-Live"}
            {name = "coredns", forProvider = {serviceAccountRoleArn = "arn:aws:iam::123456789012:role/dns", tags = {}}}
        ]
    }, _all_observed, [
        _exact_tags(_eks, "Addon", "legacy-amazon-cloudwatch-observability", _odd_tags)
        {
            apiVersion = _eks
            kind = "Addon"
            metadata.name = "legacy-amazon-cloudwatch-observability"
            spec = {
                managementPolicies = ["Observe"]
                forProvider = {
                    addonName = "amazon-cloudwatch-observability"
                    addonVersion = "v4.1.0-eksbuild.1"
                    clusterName = "legacy"
                    configurationValues = """{"containerLogs":{"enabled":false}}"""
                    region = "us-east-1"
                    resolveConflictsOnCreate = "NONE"
                    resolveConflictsOnUpdate = "OVERWRITE"
                    podIdentityAssociation = [{roleArn = "arn:aws:iam::123456789012:role/agent", serviceAccount = "cloudwatch-agent"}]
                }
            }
        }
        # Nothing but its name.
        _exact_tags(_eks, "Addon", "legacy-stormforge-optimize-live", _stamped("legacy-stormforge-optimize-live"))
        {
            apiVersion = _eks
            kind = "Addon"
            metadata.name = "legacy-stormforge-optimize-live"
            spec.forProvider = {
                "(sort(keys(@)))" = ["addonName", "clusterName", "region", "resolveConflictsOnCreate", "resolveConflictsOnUpdate", "tags"]
                addonName = "stormforge_optimize-Live"
            }
        }
        _exact_tags(_eks, "Addon", "legacy-coredns", {})
        {
            apiVersion = _eks
            kind = "Addon"
            metadata.name = "legacy-coredns"
            spec.forProvider.serviceAccountRoleArn = "arn:aws:iam::123456789012:role/dns"
        }
        _composed({Addon = 3})
    ])

    # None unless listed. They wait for the cluster, and stay while it is not
    # Ready: what stops being rendered is deleted.
    _test("no-addons-by-default", {}, _all_observed, [
        _composed({Addon = 0})
    ])
    _test("addons-wait-for-the-cluster", {
        addons.additional = [{name = "metrics-server"}]
    }, [_cp_role, _node_role, _key], [
        _composed({Addon = 0})
    ])
    _test("addons-stay-while-the-cluster-is-not-ready", {
        addons.additional = [{name = "metrics-server"}]
    }, [_cp_role, _node_role, _key, _cluster | {status.conditions = [{type = "Ready", status = "False", reason = "Unavailable"}]}], [
        _composed({Addon = 1})
    ])
    _test("addons-are-deleted-before-the-cluster", {
        addons.additional = [{name = "metrics-server"}]
    }, _all_observed + [_observed(_eks, "Addon", "legacy-metrics-server", "addon-metrics-server", {})], [
        {
            apiVersion = "protection.crossplane.io/v1beta1"
            kind = "Usage"
            metadata.name = "legacy-delete-addon-metrics-server-before-cluster"
            spec = {
                of.resourceRef.name = "legacy"
                by.resourceRef.name = "legacy-metrics-server"
            }
        }
    ])

    # A node role without an access entry: neither the entry nor the
    # association of AmazonEKSAutoNodePolicy is rendered, nor what orders their
    # deletion. The role and its attachments stay, and the Usages of the
    # cluster with its two roles and its key.
    _test("import-without-node-access-entry", {
        managementPolicies = ["Observe"]
        iam.nodeRole = {externalName = _node, accessEntry.enabled = False}
    }, _all_observed + _node_access_observed, [
        {
            apiVersion = _iam
            kind = "Role"
            metadata = {name = "legacy-node", annotations = {"crossplane.io/external-name" = _node}}
        }
        _attachment("node-worker", "${_node}/${_aws_managed}/AmazonEKSWorkerNodeMinimalPolicy")
        _composed({Role = 2, RolePolicyAttachment = 8, AccessEntry = 0, AccessPolicyAssociation = 0, Usage = 3})
    ])
    # One that has an entry without that policy states the entry with the
    # others.
    _test("import-node-access-entry-without-its-policy", {
        managementPolicies = ["Observe"]
        iam.nodeRole = {externalName = _node, accessEntry.enabled = False}
        accessEntries = [{principalArn = "arn:aws:iam::123456789012:role/${_node}", type = "EC2"}]
    }, _all_observed, [
        {
            apiVersion = _eks
            kind = "AccessEntry"
            metadata.name = "legacy-custom-0"
            spec.forProvider = {
                principalArn = "arn:aws:iam::123456789012:role/${_node}"
                type = "EC2"
            }
        }
        _composed({AccessEntry = 1, AccessPolicyAssociation = 0})
    ])
    _test("node-access-entry-enabled-true-is-the-default", {
        iam.nodeRole.accessEntry.enabled = True
    }, _all_observed + _node_access_observed, [
        {
            apiVersion = _eks
            kind = "AccessPolicyAssociation"
            metadata.name = "legacy-node-access-policy"
        }
        _composed({AccessEntry = 1, AccessPolicyAssociation = 1, Usage = 6})
    ])
]

items = _items
