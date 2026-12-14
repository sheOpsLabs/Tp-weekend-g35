Réponses aux huit questions
### Question 1 — Pourquoi PostgreSQL est-il un StatefulSet et Wiki.js un Deployment ?

PostgreSQL est une application avec état (stateful). Elle doit conserver ses données et disposer d'une identité stable.

Le StatefulSet permet d'associer un volume persistant à chaque Pod grâce à volumeClaimTemplates. Lorsqu'un Pod est remplacé, il peut retrouver son volume et ses données.

Wiki.js est déployé sous forme de Deployment, car ses données applicatives sont principalement stockées dans PostgreSQL. Ses Pods peuvent ainsi être remplacés et multipliés sans nécessiter une identité individuelle stable.

Cette architecture facilite la mise à jour et la montée en charge de Wiki.js, tout en assurant la persistance des données PostgreSQL.

### Question 2 — À quoi servent les vagues de synchronisation ici ? Que se passerait-il sans elles ?

Les vagues de synchronisation permettent de contrôler
l'ordre de déploiement des ressources par Argo CD.

Dans notre plateforme :

- La vague 0 déploie PostgreSQL et les ressources
  nécessaires à l'initialisation du stockage de sauvegarde.
- La vague 1 déploie Wiki.js, son Service, son Ingress
  et le CronJob de sauvegarde.
- La phase PostSync exécute un Job qui vérifie
  la disponibilité de Wiki.js sur /healthz.

Argo CD attend que les ressources d'une vague soient
synchronisées et saines avant de passer à la suivante.

Sans ces vagues, Wiki.js pourrait être déployé avant
que PostgreSQL soit disponible. Cela pourrait entraîner
des attentes supplémentaires ou des erreurs de connexion.

L'InitContainer constitue une protection complémentaire
en attendant que PostgreSQL accepte les connexions.

Les vagues rendent ainsi le déploiement plus prévisible
et facilitent le diagnostic des problèmes.

### Question 3 — Pourquoi la production est-elle en synchronisation manuelle ? Donner un argument pour activer selfHeal en production et un contre.

La synchronisation manuelle permet de contrôler les modifications avant leur application en production. L'opérateur peut examiner les différences entre Git et le cluster, vérifier les changements et choisir le moment du déploiement.

L'activation de selfHeal présente l'avantage de corriger automatiquement les modifications manuelles non conformes à l'état déclaré dans Git.

Cependant, elle peut également annuler une intervention d'urgence effectuée par un administrateur pendant un incident.

Dans ce projet, la synchronisation manuelle de la production privilégie le contrôle des changements, tandis que le staging utilise une synchronisation automatique avec prune et selfHeal.

### Question 4 — Quelle est la différence entre le rollback de la console Argo CD et un git revert ? Lequel utiliser en staging, et pourquoi ?

Le rollback Argo CD permet de revenir à une révision précédemment déployée à partir de l'historique de l'application. Cependant, cette opération ne modifie pas le dépôt Git.

Le git revert crée un nouveau commit qui annule les modifications introduites par un commit précédent, tout en conservant l'historique Git.

Dans un environnement GitOps, Git constitue la source de vérité. Le git revert permet donc de corriger durablement l'état désiré de l'application.

En staging, je privilégie le git revert, car la synchronisation automatique est activée. Le rollback Argo CD nécessite de désactiver préalablement cette synchronisation automatique.

Lors du scénario S2, j'ai utilisé git revert pour annuler l'introduction d'un tag d'image inexistant. Argo CD a ensuite automatiquement rétabli la version fonctionnelle de Wiki.js.

### Question 5 — Le Secret wiki-db n'est pas dans Git. Citer deux inconvénients de ce choix et deux solutions utilisées en entreprise.

Le stockage du Secret en dehors de Git évite de publier les identifiants PostgreSQL dans le dépôt. Cependant, cette approche présente deux inconvénients :

1. La reconstruction d'un environnement nécessite une intervention supplémentaire pour recréer le Secret.
2. La gestion manuelle des Secrets complique leur traçabilité, leur rotation et leur cohérence entre les environnements.

Deux solutions utilisées en entreprise sont :

- Sealed Secrets : permet de versionner une représentation chiffrée du Secret dans Git. Un contrôleur Kubernetes assure ensuite son déchiffrement.
- External Secrets Operator : permet de récupérer les informations sensibles depuis un gestionnaire externe, comme HashiCorp Vault ou AWS Secrets Manager, puis de créer les Secrets Kubernetes correspondants.

Ces solutions facilitent l'automatisation tout en évitant de stocker les mots de passe en clair dans Git.

Le scénario S5 a démontré concrètement cette limite : après la suppression du namespace staging, j'ai dû recréer manuellement le Secret wiki-db.
### Question 6 — Pourquoi helm list -n wiki-prod ne montre-t-il rien alors que tout est déployé avec un chart Helm ?

Argo CD utilise Helm comme moteur de génération des manifestes Kubernetes.

Il effectue le rendu des templates Helm, puis applique et supervise les ressources Kubernetes lui-même.

Contrairement à une installation classique avec helm install, Argo CD ne crée pas de release Helm enregistrée dans le cluster.

Par conséquent, les ressources sont présentes dans Kubernetes et suivies par Argo CD, mais elles ne sont pas répertoriées par la commande helm list.

### Question 7 — Que protège exactement l'AppProject ? Montrer cette protection en essayant de déployer dans default avec le projet wiki.

L'AppProject définit le périmètre dans lequel les applications Argo CD d'un projet sont autorisées à fonctionner.

Dans notre configuration, le projet wiki impose les restrictions suivantes :

- Un seul dépôt Git source autorisé.
- Deux namespaces de destination autorisés : wiki-staging et wiki-prod.
- Uniquement le cluster Kubernetes local.
- Interdiction des ressources de niveau cluster.
- Interdiction de gérer les ResourceQuota et LimitRange.

La détection des ressources orphelines est également activée afin de signaler les ressources non suivies par les applications Argo CD. Il s'agit d'un mécanisme d'avertissement et non d'une interdiction.

Pour vérifier les restrictions de destination, j'ai exécuté :

```bash
argocd app create wiki-test-interdit \
  --project wiki \
  --repo https://github.com/sheOpsLabs/Tp-weekend-g35.git \
  --revision main \
  --path charts/wiki-platform \
  --dest-server https://kubernetes.default.svc \
  --dest-namespace default \
  --values values-staging.yaml
```

Résultat : Argo CD a refusé la création de l'application avec une erreur InvalidSpecError, car le namespace default ne figure pas parmi les destinations autorisées.

La commande argocd app list a confirmé que l'application de test n'avait pas été créée et que les deux applications existantes étaient toujours Synced et Healthy.

Ce test démontre que l'AppProject empêche les applications du projet wiki de cibler des namespaces non autorisés. Cette protection complète les mécanismes de sécurité Kubernetes, mais ne remplace pas le RBAC Kubernetes pour les utilisateurs ayant un accès direct au cluster.

### Question 8 — La sauvegarde est sur un PVC du même cluster. Pourquoi est-ce insuffisant en production réelle ? Que proposer ?

Une sauvegarde stockée dans le même cluster que la base de données reste exposée à certains risques communs : destruction du cluster, panne du stockage, erreur humaine ou compromission de l'infrastructure.

Dans ce projet, la StorageClass local-path utilise le stockage local des nœuds. La sauvegarde n'offre donc pas une protection suffisante contre la perte du nœud qui héberge son volume.

En production réelle, je proposerais :

- L'externalisation des sauvegardes vers un stockage objet indépendant, compatible S3.
- Le chiffrement des sauvegardes pendant leur transfert et leur stockage.
- Une politique de rétention avec plusieurs versions et, si possible, des sauvegardes immuables.
- Des tests réguliers de restauration.
- La définition d'objectifs RPO et RTO pour encadrer la perte de données acceptable et le délai de reprise.

Pour les bases critiques, une stratégie de sauvegarde physique associée à l'archivage des journaux WAL permettrait également une restauration à un instant précis.

Le scénario S4 a validé la restauration logique PostgreSQL, mais ne garantit pas la récupération des données en cas de destruction complète du cluster.

## Lot 5 — Scénarios d'exploitation

### S1 — Évolution et promotion staging vers prod

**Objectif :** isoler PostgreSQL en activant progressivement la NetworkPolicy.

**Actions réalisées :**

- Vérification du CNI Calico, qui prend en charge les NetworkPolicies.
- Test de connexion à PostgreSQL depuis un Pod quelconque avant activation.
- Passage du chart wiki-platform de la version 0.1.0 à 0.2.0.
- Activation de networkPolicy.enabled dans values-staging.yaml.
- Validation du chart avec helm lint.
- Commit b647b0e : feat(chart): enable NetworkPolicy in staging and bump version to 0.2.0.
- Publication du commit et synchronisation automatique de staging.

**Tests de sécurité :**

```bash
kubectl run test-db-apres -n wiki-staging \
  --image=postgres:16-alpine \
  --restart=Never --rm -i --command -- \
  pg_isready -h wiki-staging-postgresql -t 5
```

Résultat : PostgreSQL ne répond plus au Pod non autorisé.

```bash
kubectl run test-db-autorise -n wiki-staging \
  --image=postgres:16-alpine \
  --labels='db-access=true' \
  --restart=Never --rm -i --command -- \
  pg_isready -h wiki-staging-postgresql -t 5
```

Résultat : PostgreSQL accepte les connexions du Pod autorisé.

Wiki.js reste accessible avec un code HTTP 200.

**Promotion en production :**

- Activation de la NetworkPolicy dans values-prod.yaml.
- Commit 75d7c38 : feat(prod): promote NetworkPolicy to production.
- Vérification du diff dans la console Argo CD.
- Synchronisation manuelle de wiki-prod.
- Répétition des tests réseau en production.

**Observations Argo CD :** staging se synchronise automatiquement. La production reste OutOfSync jusqu'à la validation manuelle. Après synchronisation, les deux applications sont Synced et Healthy.

**Conclusion :** la promotion progressive permet de valider une évolution de sécurité en staging avant son application en production. La NetworkPolicy est fonctionnelle grâce au CNI Calico. Le filtrage par label constitue une isolation réseau, mais ne remplace pas l'authentification PostgreSQL.


### S2 — Mauvaise version poussée en staging

**Objectif :** simuler une erreur de version applicative et corriger l'incident conformément aux principes GitOps.

**Actions réalisées :**

J'ai ajouté le tag inexistant 2.5-hotfix dans values-staging.yaml.

Commit 18e5120 : test(staging): simulate invalid image tag for S2.

Après publication, Argo CD a automatiquement synchronisé staging.

**Observations :**

- Le nouveau Pod présente les états ErrImagePull puis ImagePullBackOff.
- Kubernetes ne parvient pas à télécharger l'image ghcr.io/requarks/wiki:2.5-hotfix.
- Argo CD affiche une application Synced mais Progressing, puis Degraded.
- L'ancien Pod fonctionnel reste disponible pendant la mise à jour.
- Le site continue de répondre avec un code HTTP 200.

**Correction :**

```bash
git revert --no-commit 18e5120
helm lint charts/wiki-platform \
  -f charts/wiki-platform/values-staging.yaml
```

Après vérification des modifications, j'ai créé le commit 59cd544 : fix(staging): revert invalid Wiki.js image tag.

La publication du commit correctif a déclenché une nouvelle synchronisation automatique.

**Résultat :** le tag 2.5 est rétabli, le Pod défectueux est supprimé et staging retrouve les états Synced et Healthy.

**Conclusion :** une application peut être synchronisée avec Git tout en étant défaillante. Il faut donc surveiller simultanément les états Sync et Health. Le git revert permet de corriger durablement l'état désiré tout en conservant la traçabilité de l'incident.

### S3 — Modification manuelle en prod (drift)

**Objectif :** comparer le traitement d'une modification manuelle en production et en staging.

**Simulation en production :**

```bash
kubectl -n wiki-prod scale deploy wiki-prod --replicas=1
argocd app get wiki-prod --refresh
argocd app diff wiki-prod
```

**Observations :**

Le nombre de réplicas passe de deux à un. Argo CD détecte la divergence et affiche OutOfSync, tandis que l'application reste Healthy.

La production étant configurée en synchronisation manuelle, Argo CD ne corrige pas automatiquement cette modification.

Après vérification du diff, j'ai exécuté :

```bash
argocd app sync wiki-prod
```

La synchronisation s'est terminée avec succès en 27 secondes. Le nombre de réplicas est revenu à deux.

**Comparaison en staging :**

```bash
kubectl -n wiki-staging scale deploy wiki-staging --replicas=2
argocd app get wiki-staging --refresh
```

Argo CD a automatiquement rétabli le nombre de réplicas à un grâce à selfHeal.

Les événements Kubernetes confirment la création d'un réplica supplémentaire, suivie de sa suppression automatique.

**Conclusion :** la production privilégie le contrôle humain des changements, tandis que staging privilégie la convergence automatique vers l'état déclaré dans Git. Aucun commit n'a été nécessaire, car l'état désiré dans Git était déjà correct.


### S4 — Sauvegarde et restauration

**Objectif :** vérifier la capacité de récupération des données après la suppression d'une page Wiki.js en production.

#### 1. Déclenchement manuel de la sauvegarde

```bash
JOB="wiki-prod-backup-manual-$(date +%H%M%S)"

kubectl -n wiki-prod create job \
  --from=cronjob/wiki-prod-backup "$JOB"

kubectl wait -n wiki-prod \
  --for=condition=complete job/"$JOB" \
  --timeout=120s

kubectl logs -n wiki-prod job/"$JOB"
```

Le Job wiki-prod-backup-manual-191836 s'est terminé avec succès en trois secondes.

Fichier produit : wiki-20261214-191836.sql.gz.

#### 2. Vérification de la sauvegarde

J'ai créé un Pod temporaire de restauration utilisant l'image postgres:16-alpine, le label db-access=true, le Secret wiki-db et le PVC wiki-prod-backup monté en lecture seule.

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: wiki-restore-check
  namespace: wiki-prod
  labels:
    db-access: "true"
spec:
  restartPolicy: Never
  containers:
    - name: postgres
      image: postgres:16-alpine
      command: ["sleep", "3600"]
      resources:
        requests:
          cpu: 100m
          memory: 128Mi
        limits:
          cpu: 500m
          memory: 256Mi
      env:
        - name: PGHOST
          value: wiki-prod-postgresql
        - name: PGUSER
          value: wiki
        - name: PGDATABASE
          value: wiki
        - name: PGPASSWORD
          valueFrom:
            secretKeyRef:
              name: wiki-db
              key: password
      volumeMounts:
        - name: backup
          mountPath: /backups
          readOnly: true
  volumes:
    - name: backup
      persistentVolumeClaim:
        claimName: wiki-prod-backup
```

Ce manifeste temporaire a été appliqué uniquement dans le cadre du scénario de restauration.

```bash
kubectl wait -n wiki-prod \
  --for=condition=Ready pod/wiki-restore-check \
  --timeout=120s

kubectl exec -n wiki-prod wiki-restore-check -- sh -c '
set -eu
ls -lh /backups
gzip -t /backups/wiki-20261214-191836.sql.gz
pg_isready
'
```

Deux sauvegardes sont présentes : une sauvegarde automatique de 24,6 Kio et une sauvegarde manuelle de 25,8 Kio.

Le contrôle gzip confirme l'intégrité du fichier compressé.

J'ai également vérifié la présence du chemin procedure-vpn dans la sauvegarde et dans la base PostgreSQL.

#### 3. Simulation de la perte de données

J'ai supprimé la page « Procédure VPN » depuis l'interface Wiki.js.

```bash
kubectl exec -n wiki-prod wiki-restore-check -- \
  psql -v ON_ERROR_STOP=1 \
  -c "SELECT id, path, title FROM pages WHERE path = 'procedure-vpn';"
```

Résultat : zéro ligne.

#### 4. Préparation de la restauration

Pour éviter les écritures concurrentes, j'ai temporairement arrêté Wiki.js.

```bash
kubectl -n wiki-prod scale deployment wiki-prod --replicas=0

kubectl wait -n wiki-prod --for=delete pod \
  -l app.kubernetes.io/name=wiki-platform,app.kubernetes.io/instance=wiki-prod \
  --timeout=120s

kubectl exec -n wiki-prod wiki-restore-check -- \
  psql -v ON_ERROR_STOP=1 \
  -c "SELECT pid, application_name, state FROM pg_stat_activity WHERE datname = current_database() AND pid <> pg_backend_pid();"
```

L'absence de connexions concurrentes a été vérifiée. Argo CD affiche OutOfSync en raison de l'arrêt volontaire des réplicas.

#### 5. Restauration PostgreSQL

```bash
kubectl exec -n wiki-prod wiki-restore-check -- sh -c '
set -eu
set -o pipefail
gzip -dc /backups/wiki-20261214-191836.sql.gz |
psql -X -q -v ON_ERROR_STOP=1 --single-transaction
echo "RESTAURATION SQL : SUCCES"
'
```

La restauration transactionnelle s'est terminée sans erreur.

La requête de vérification sur la table pages retourne de nouveau la page « Procédure VPN », avec son identifiant initial 2.

#### 6. Remise en service

```bash
argocd app diff wiki-prod
argocd app sync wiki-prod

kubectl rollout status deployment/wiki-prod \
  -n wiki-prod --timeout=180s
```

Le diff a confirmé que le nombre de réplicas devait uniquement passer de zéro à deux.

La synchronisation manuelle s'est terminée avec succès en 25 secondes.

Les deux Pods Wiki.js sont Running, le Job PostSync est réussi et le site répond avec un code HTTP 200.

La vérification dans le navigateur confirme la restauration du contenu de la page.

#### 7. Nettoyage

```bash
kubectl delete pod wiki-restore-check -n wiki-prod
kubectl get deployment,sts,pvc -n wiki-prod
argocd app list
```

Les volumes persistants sont conservés. Les deux applications sont Synced et Healthy.

**Conclusion :** la restauration des données a réussi. GitOps assure la remise en conformité des ressources applicatives, tandis que la sauvegarde PostgreSQL assure la récupération des données métier.

Cette restauration complète implique une indisponibilité temporaire et la perte des éventuelles modifications effectuées après la sauvegarde. Une sauvegarde externalisée est nécessaire pour couvrir la perte du cluster.


### S5 — Désastre en staging

**Objectif :** évaluer la capacité de reconstruction de staging après la suppression complète de son namespace.

#### 1. Simulation du désastre

```bash
kubectl delete namespace wiki-staging
argocd app get wiki-staging --refresh
argocd app list
kubectl get pv
```

**Observations :**

- Le namespace wiki-staging disparaît.
- Argo CD affiche OutOfSync et Missing.
- Sept ressources applicatives sont manquantes.
- Les tentatives de synchronisation automatique échouent.
- L'ancien PV PostgreSQL passe à Released, puis disparaît conformément à sa politique Delete.
- La production reste Synced et Healthy.

#### 2. Reconstruction du socle

```bash
sed '/^# ENVIRONNEMENT PRODUCTION/,$d' \
  platform/namespaces.yaml | kubectl apply -f -

kubectl -n wiki-staging create secret generic wiki-db \
  --from-literal=password="$(openssl rand -base64 24)"
```

Seuls le namespace staging, sa ResourceQuota, son LimitRange et son Secret sont recréés.

Le Secret est généré hors Git.

#### 3. Reconstruction applicative

Argo CD avait épuisé ses cinq tentatives de synchronisation automatique lorsque le namespace était absent.

Après vérification du diff, j'ai donc relancé manuellement la synchronisation.

```bash
argocd app diff wiki-staging
argocd app sync wiki-staging

kubectl rollout status deployment/wiki-staging \
  -n wiki-staging --timeout=180s

kubectl get deploy,sts,pods,pvc,ingress,networkpolicy \
  -n wiki-staging

argocd app list
```

Les ressources applicatives sont recréées, ainsi qu'un nouveau volume PostgreSQL de 1 Gi.

Le Job PostSync se termine avec succès et le site retourne HTTP 200.

L'assistant d'installation de Wiki.js réapparaît, confirmant la perte de la configuration précédente.

J'ai terminé la réinstallation de Wiki.js staging et vérifié son écran d'accueil.

#### 4. Éléments perdus et conservés

| Éléments | Résultat |
|---|---|
| Namespace, quotas et LimitRange | Supprimés puis recréés |
| Ressources applicatives | Reconstruites depuis Git |
| Secret wiki-db | Recréé manuellement |
| Ancien volume PostgreSQL | Supprimé |
| Données et configuration Wiki.js | Perdues |
| Charts Helm et fichiers de valeurs | Conservés dans Git |
| ApplicationSet et AppProject | Conservés dans le namespace argocd |
| Production | Inchangée |

#### 5. Automatisation de la reconstruction

Pour automatiser entièrement la reconstruction, il faudrait :

- Une application GitOps dédiée au socle plateforme, avec les permissions nécessaires pour gérer les namespaces, quotas et LimitRange.
- Sealed Secrets ou External Secrets Operator pour recréer automatiquement les Secrets.
- Une stratégie de synchronisation et de nouvelles tentatives adaptée.
- Des sauvegardes externalisées et une procédure automatisée de restauration des données.

**Conclusion :** GitOps permet de reconstruire les ressources déclaratives, mais ne suffit pas à récupérer les données persistantes ni les Secrets absents du dépôt. La reconstruction de staging a réussi sans modification de la production.
