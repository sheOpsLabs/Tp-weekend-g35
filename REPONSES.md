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


## Lot 5 — Scénarios d'exploitation

### S1 — Évolution et promotion staging vers prod



### S2 — Mauvaise version poussée en staging



### S3 — Modification manuelle en prod (drift)



### S4 — Sauvegarde et restauration



### S5 — Désastre en staging

