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

## 4. Chart Helm Wiki Platform

Le chart `charts/wiki-platform` regroupe Wiki.js et PostgreSQL
dans une plateforme configurable selon l'environnement.

### Fonctionnalités

- Dépendance locale vers le chart PostgreSQL.
- Deployment Wiki.js avec nombre de réplicas configurable.
- InitContainer attendant la disponibilité de PostgreSQL.
- Sondes de santé HTTP sur /healthz.
- Mode haute disponibilité applicative configurable.
- Possibilité d'utiliser une base PostgreSQL externe.
- Service ClusterIP et Ingress NGINX.
- Sauvegardes PostgreSQL automatisées et compressées.
- Volume de sauvegarde protégé contre la suppression par Helm et Argo CD.
- Job d'initialisation du volume de sauvegarde.
- Job de vérification post-déploiement.
- NetworkPolicy configurable.
- Validation des paramètres avec un schéma JSON.

### Configuration des environnements

| Paramètre | Staging | Production |
|---|---|---|
| Namespace | wiki-staging | wiki-prod |
| Réplicas Wiki.js | 1 | 2 |
| Mode HA applicatif | Désactivé | Activé |
| Hôte Ingress | wiki-staging.tp.local | wiki.tp.local |
| Stockage PostgreSQL | 1Gi | 3Gi |
| Sauvegardes | Désactivées | Activées |
| Fréquence | - | Tous les jours à 02h00 |
| Rétention | - | 7 jours |
| Stockage des sauvegardes | - | 5Gi |
| NetworkPolicy initiale | Désactivée | Désactivée |

La NetworkPolicy sera activée progressivement lors des scénarios
de validation GitOps.

### Gestion des dépendances

Depuis la racine du dépôt :

```bash
cd charts/wiki-platform
helm dependency update
helm dependency list
```

Le fichier Chart.lock est versionné. Les archives Helm générées
localement sont exclues du dépôt Git.

### Validation des configurations

```bash
helm lint . -f values-staging.yaml
helm lint . -f values-prod.yaml

helm template wiki-staging . -f values-staging.yaml
helm template wiki-prod . -f values-prod.yaml
```

### Tests de validation négatifs

Les commandes suivantes doivent échouer :

```bash
helm template t . --set replicaCount=deux
helm template t . --set replicaCount=0
helm template t . --set replicaCount=6
helm template t . --set-string image.tag=""
helm template t . --set ingress.host=wiki_invalide
helm template t . --set postgresql.enabled=false
```

### Ordre de synchronisation Argo CD

- Vague 0 : PostgreSQL, stockage de sauvegarde et Job d'initialisation.
- Vague 1 : Wiki.js, Service, Ingress et CronJob de sauvegarde.
- Phase PostSync : vérification de la disponibilité de Wiki.js.

La NetworkPolicy, lorsqu'elle est activée, appartient à la vague 0.

### Sécurité et limites

Les mots de passe sont récupérés depuis les Secrets Kubernetes
existants et ne sont jamais stockés dans les valeurs Helm.

Le stockage local-path ne constitue pas un stockage hautement
disponible. PostgreSQL reste déployé avec un seul réplica.

Les commandes Helm précédentes servent uniquement à valider
et générer les manifestes. Le déploiement applicatif est réalisé
exclusivement via Argo CD.

## 5. Déploiement GitOps avec Argo CD

