# Guide d'administration

[English](../administration-guide.md) · [Deutsch](../de/administrationshandbuch.md) · **Français**

Les pages de détail liées sont en anglais.

Destiné à la personne qui exploite une instance EventLetter : comptes, envoi, mises à jour, sauvegardes, sécurité et supervision. Commencez par installer l'instance avec le [Guide d'installation](guide-d-installation.md).

Autres manuels : [Guide de l'utilisateur](guide-de-l-utilisateur.md)

## 1. Devoirs et responsabilité

Vous êtes l'exploitant. EventLetter ne prétend pas qu'une instance soit conforme au RGPD. Les obligations habituelles sont un registre des activités de traitement, des contrats avec les sous-traitants (hébergement, service d'email), votre propre politique de confidentialité, la sécurité du serveur et un plan en cas de violation de données. Lisez [What you remain responsible for](../../operator-duties.md) et saisissez votre politique de confidentialité sous **Paramètres**, **Confidentialité** de chaque projet.

## 2. Comptes, projets et rôles

- Les administrateurs de l'instance créent les comptes sous **Utilisateurs** et un projet pour chaque groupe. Conservez dans un projet distinct les contacts qu'un groupe ne doit pas voir.
- Avec `DISABLE_REGISTRATION=true`, personne ne peut s'inscrire de lui-même.
- Chaque membre d'un projet a l'un des quatre rôles : Responsable, Édition, Aide, Lecture ([Roles](../../roles.md)). Un membre sans rôle choisi est responsable.
- Protégez les comptes avec l'authentification à deux facteurs ou des clés d'accès (passkeys). `TWO_FACTOR` vaut `optional`, `required` ou `off` ([Two-factor sign-in](../../two-factor.md), [Configuration](../../configuration.md#sign-in-and-sessions)). La même page explique comment réinitialiser le second facteur d'un utilisateur.
- Une clé d'accès permet aussi de se connecter sans adresse e-mail ni mot de passe ([détails](../../two-factor.md#sign-in-with-a-passkey-alone)). Un nouveau mot de passe ne supprime pas les clés d'accès ; après une réinitialisation, la page les énumère, chacune avec un bouton pour la supprimer.

## 3. Configuration

Tout se règle avec des variables d'environnement dans `.env` ([Configuration](../../configuration.md)). Après une modification, exécutez de nouveau `docker compose up -d`. Les principaux groupes :

| Sujet | Où |
|---|---|
| Domaine, inscription, vérification des mises à jour | [Instance](../../configuration.md#instance) |
| Emails système | [System email (SMTP)](../../configuration.md#system-email-smtp) |
| Vitesse d'envoi et connexions | [Sending](../../configuration.md#sending) |
| Domaine d'expédition avec SPF, DKIM, DMARC | [Sender domain](../../configuration.md#sender-domain) |
| Protection antispam des formulaires | [Spam protection for forms](../../configuration.md#spam-protection-for-forms) |
| Logo, couleurs, polices | [Theme](../../configuration.md#theme), [Theming](../../theming.md) |
| Événements et sondages | [Events and polls](../../configuration.md#events-and-polls) |

## 4. Envoi des emails

- Les campagnes partent via les expéditeurs d'un projet, les emails système via le serveur `MAILER_SMTP_*`.
- Vérifiez chaque expéditeur avec un email de test, y compris sur un téléphone.
- Les grandes campagnes sont envoyées lentement à dessein : `SMTP_MAX_CONNECTIONS` limite les connexions ouvertes (3 par défaut, de 1 à 5 autorisé). N'augmentez cette valeur que si votre serveur de messagerie le permet.
- Problèmes de distribution et rebonds : [Email delivery](../../events.md#email-delivery) et [Troubleshooting](../../troubleshooting.md#emails).

## 5. Mises à jour

1. Lisez le [journal des modifications](../../../CHANGELOG.md) et les notes de chaque version entre la vôtre et la nouvelle ([Upgrading](../../upgrading.md)).
2. Faites une sauvegarde et vérifiez qu'elle est complète.
3. Définissez `EVENTLETTER_VERSION` dans `.env`, puis :

   ```sh
   docker compose pull
   docker compose up -d
   docker compose logs -f eventletter
   ```

Les migrations s'exécutent au démarrage. Les administrateurs voient une note lorsqu'une version plus récente est disponible (désactivez la vérification quotidienne avec `DISABLE_UPDATE_CHECK=true`).

**Retour en arrière :** restaurez la sauvegarde effectuée avant la mise à jour et définissez l'ancienne version. Il ne suffit pas de rétablir uniquement la version de l'image ([Rolling back](../../upgrading.md#rolling-back)).

## 6. Sauvegarde et restauration

Sauvegardez la base de données, le volume des fichiers téléversés et, séparément, le fichier `.env` avec `SECRET_KEY_BASE`. Le script `ops/backup.sh` s'en charge, conserve `BACKUP_KEEP_DAYS` jours et écrit un fichier d'état que la page **Sauvegardes** affiche (**Compte et infos**). Lancez-le depuis cron, copiez les sauvegardes hors du serveur, conservez-les chiffrées et testez une restauration au moins une fois ([Backup and restore](../../backup.md)). Après une mise à jour, reprenez le script de la nouvelle version.

Les administrateurs peuvent aussi télécharger la dernière sauvegarde sur la page **Sauvegardes**, chiffrée avec votre clé publique. Cette fonction est désactivée tant que vous ne l'avez pas mise en place ([Download in the browser](../../backup.md#download-in-the-browser)). La page redemande le mot de passe, autorise trois téléchargements par heure, avertit chaque administrateur par e-mail et tient un journal pendant 12 mois.

Une restauration fait réapparaître des réponses de sondages de dates ouverts qui avaient été supprimées entre-temps. Répétez ces suppressions avant de démarrer l'application ([Open date polls after a restore](../../backup.md#open-date-polls-after-a-restore)).

## 7. Sécurité

- Ne servez qu'en HTTPS et maintenez le serveur à jour.
- Indiquez votre proxy inverse dans `TRUSTED_PROXIES` ([Configuration](../../configuration.md#sign-in-and-sessions)). Sans cela, la limite des mots de passe erronés ne compte que par adresse e-mail. Avec cela, les limites comptent aussi par adresse IP, une adresse IPv6 avec tout son réseau /64.
- Gardez `SECRET_KEY_BASE` secret. Restaurez avec la même valeur, faute de quoi les utilisateurs ayant l'authentification à deux facteurs devront utiliser un code de récupération.
- Les clés de l'instance (supervision, exploitation) sont distinctes des clés de projet ([Instance keys](../../admin-api.md)). Accordez à chaque clé le minimum de droits nécessaires.
- Les listes de personnes ne quittent le système que là où l'instance et le projet le permettent ([Exports](../../exports.md)).
- Comptage des clics et clés de l'instance : [What you remain responsible for](../../operator-duties.md#counting-clicks-in-newsletters).
- La comparaison d'un sondage de dates avec son propre agenda est désactivée tant que vous n'avez pas défini `POLLS_CALENDAR_CHECK=true` ; le serveur récupère alors des adresses que les personnes saisissent. Faites d'abord ce qu'indique [Comparing with a calendar](../../operator-duties.md#comparing-with-a-calendar).

## 8. Supervision et exploitation

Avec `ADMIN_API_ENABLED=true`, l'interface des clés d'instance propose l'état, la supervision, l'arrêt de tous les envois et un mode maintenance ([Instance keys](../../admin-api.md)). Faites signaler par cron ou par votre supervision tout code de sortie différent de 0 du script de sauvegarde. Le journal est le premier endroit où chercher : `docker compose logs --tail 200 eventletter`.

## 9. Corbeille et données

Les contacts, campagnes, sondages et brouillons supprimés restent 30 jours dans la [corbeille](../../trash.md). `MESSAGE_RETENTION_DAYS` (30 par défaut) définit après combien de jours le texte des messages envoyés et en échec est supprimé ; les compteurs et statistiques sont conservés. Les noms et les réponses des sondages sont supprimés après le délai que chaque projet fixe sous **Paramètres du projet → Données** ([durée de conservation](../../polls.md#how-long-answers-are-kept)). Les nouveaux projets commencent avec 12 mois. **Les projets qui existaient avant ce réglage n'ont pas de délai :** demandez aux responsables d'en saisir un. Pour une personne qui demande ses données, voir [Exports](../../exports.md).

## 10. Dépannage

[Troubleshooting](../../troubleshooting.md) énumère les symptômes et les remèdes : le conteneur ne démarre pas, site inaccessible, emails, événements, thème, liens qui ne fonctionnent plus, après une mise à jour.
