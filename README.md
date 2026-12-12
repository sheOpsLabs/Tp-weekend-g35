# TP week-end G35 — Mise en production d'un wiki interne en GitOps

## Présentation du projet

Déploiement d'une plateforme Wiki.js avec PostgreSQL dans deux environnements Kubernetes : staging et production.

La solution repose sur Helm et Argo CD, avec une gestion déclarative des déploiements selon l'approche GitOps.

## 1. Prérequis

- Cluster Kubernetes opérationnel.
- Ingress NGINX.
- Helm 4.
- Argo CD et sa CLI.
- StorageClass par défaut.
- Git et OpenSSL.

### Vérification des prérequis

```bash
kubectl get nodes
kubectl get ingressclass
kubectl get sc
helm version
argocd app list
```

### Installation de la StorageClass si absente

```bash
kubectl apply -f https://raw.githubusercontent.com/rancher/local-path-provisioner/master/deploy/local-path-storage.yaml

kubectl patch storageclass local-path -p '{"metadata":{"annotations":{"storageclass.kubernetes.io/is-default-class":"true"}}}'
```

## 2. Déploiement du socle plateforme

Depuis la racine du dépôt :

```bash
kubectl apply -f platform/namespaces.yaml
```

Ce manifeste crée les namespaces wiki-staging et wiki-prod, leurs ResourceQuota et leurs LimitRange.

### Quotas des environnements

| Ressource | Staging | Production |
|---|---:|---:|
| CPU requests | 1 | 2 |
| Mémoire requests | 1Gi | 2Gi |
| Mémoire limits | 2Gi | 4Gi |
| Stockage | 5Gi | 10Gi |
| PVC | 3 | 6 |
| Pods | 10 | 20 |

### Création des Secrets

Pour une installation initiale :

```bash
for ns in wiki-staging wiki-prod; do
  kubectl -n "$ns" create secret generic wiki-db \
    --from-literal=password="$(openssl rand -base64 24)"
done
```

Les mots de passe sont générés indépendamment et ne doivent jamais être versionnés dans Git.

### Vérification

```bash
kubectl get ns wiki-staging wiki-prod --show-labels

for ns in wiki-staging wiki-prod; do
  kubectl get resourcequota,limitrange -n "$ns"
  kubectl get secret wiki-db -n "$ns"
done
```

## 3. Chart Helm PostgreSQL

Le chart `charts/postgresql` permet de déployer une instance PostgreSQL 16 Alpine avec un stockage persistant.

### Caractéristiques

- StatefulSet avec un seul réplica.
- Service ClusterIP sur le port 5432.
- Service Headless pour l'identité réseau du StatefulSet.
- Stockage persistant configurable.
- Authentification via un Secret Kubernetes existant.
- Sondes de santé basées sur pg_isready.
- Synchronisation Argo CD en vague 0.

### Validation du chart

```bash
helm lint charts/postgresql --set auth.existingSecret=wiki-db

helm template test-db charts/postgresql \
  --set auth.existingSecret=wiki-db
```

Le paramètre `auth.existingSecret` est obligatoire. Aucun mot de passe ne doit être enregistré dans les fichiers Helm ou dans Git.

Ces commandes permettent de valider le chart sans déployer de ressources dans Kubernetes.

Le déploiement sera réalisé via Argo CD.
