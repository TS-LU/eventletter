# Guide d'installation

[English](../installation-guide.md) · [Deutsch](../de/installationshandbuch.md) · **Français**

Les pages de détail liées sont en anglais.

Ce guide vous accompagne d'un serveur Linux vide jusqu'à une instance EventLetter en service. Il rassemble les étapes en un seul endroit ; les pages vers lesquelles il renvoie contiennent les détails. Prévoyez environ 30 minutes si le DNS et un service SMTP sont prêts.

Autres manuels : [Guide d'administration](guide-d-administration.md) ·
[Guide de l'utilisateur](guide-de-l-utilisateur.md)

## 1. Ce dont vous avez besoin

| Élément | Remarques |
|---|---|
| Un serveur Linux | Docker Engine et Docker Compose v2, au moins 1 Go de RAM libre et 5 Go d'espace disque |
| Un domaine ou sous-domaine | Par exemple `events.example.org`, pointant vers le serveur |
| Un reverse proxy avec TLS | nginx, Caddy, Apache, Traefik ou Plesk. Le conteneur écoute uniquement sur `127.0.0.1:4000` |
| Un service SMTP | Pour les emails système et pour l'envoi. Idéalement sur son propre sous-domaine d'expédition, tel que `mail.example.org` |

EventLetter fonctionne à partir de l'image de conteneur publique `ghcr.io/ts-lu/eventletter` avec PostgreSQL. Aucun autre logiciel n'est nécessaire sur le serveur.

## 2. Récupérer les fichiers

```sh
mkdir eventletter && cd eventletter
curl -fsSLO https://raw.githubusercontent.com/TS-LU/eventletter/main/deploy/compose.yaml
curl -fsSL https://raw.githubusercontent.com/TS-LU/eventletter/main/deploy/.env.example -o .env
chmod 600 .env
```

## 3. Configurer

Modifiez `.env`. Définissez au minimum :

| Variable | Valeur |
|---|---|
| `EVENTLETTER_VERSION` | La dernière [version](https://github.com/TS-LU/eventletter/releases) |
| `URL_HOST` | Votre domaine |
| `SECRET_KEY_BASE` | `openssl rand -base64 64 \| tr -d '\n'` |
| `POSTGRES_PASSWORD` | `openssl rand -hex 24` |
| `KEILA_USER` | Adresse email du premier administrateur |
| `KEILA_PASSWORD` | Mot de passe initial, d'au moins dix caractères |
| `MAILER_SMTP_*` | Votre service SMTP |

Gardez `.env` hors du contrôle de version et hors des sauvegardes lisibles par d'autres personnes. Toutes les variables sont décrites dans [Configuration](../../configuration.md).

## 4. Démarrer

```sh
docker compose up -d
docker compose logs -f eventletter
```

Après le premier démarrage réussi, supprimez `KEILA_PASSWORD` de `.env`.

## 5. Reverse proxy et TLS

Redirigez le trafic HTTPS de votre domaine vers `http://127.0.0.1:4000` et laissez passer les WebSockets, car l'éditeur utilise des connexions en direct. Envoyez l'en-tête `Strict-Transport-Security` une fois que tout fonctionne en HTTPS. Des exemples pour nginx et Plesk figurent dans [Installation](../../installation.md#4-reverse-proxy) et [Installation with Plesk](../../installation-plesk.md).

## 6. Première connexion

1. Ouvrez `https://<votre domaine>` et connectez-vous avec le compte administrateur.
2. Lisez la page **Informations importantes avant le démarrage**. Elle énumère ce que vous assumez en tant qu'exploitant ([What you remain responsible for](../../operator-duties.md)).
3. Créez un projet et ajoutez un expéditeur. Envoyez-vous un email de test avant d'importer le moindre contact.
4. Sous **Thème**, définissez le logo, les couleurs et le nom ([Theming](../../theming.md)).
5. Activez l'authentification à deux facteurs pour les administrateurs ([Two-factor sign-in](../../two-factor.md)).

Pour configurer une instance pour un tiers sans inscription ouverte ni email, voir [Set up a project from the command line](../../installation.md#set-up-a-project-from-the-command-line).

## 7. Essayer sans envoyer de vrais emails

Pour une instance de test, utilisez le module complémentaire Mailpit : chaque email arrive dans Mailpit et rien n'atteint de vraies personnes. Utilisez des contacts fictifs, jamais une copie de la liste des membres. Voir [Test instance without real email](../../installation.md#test-instance-without-real-email).

## 8. Avant le premier vrai email

- Configurez SPF, DKIM et DMARC pour le domaine d'expédition ([Sender domain](../../configuration.md#sender-domain)).
- Définissez `DISABLE_REGISTRATION=true` afin que seul l'administrateur crée des comptes.
- Mettez en place la sauvegarde et testez une restauration une fois ([Backup and restore](../../backup.md)).
- Lisez les [Tips](../../tips.md).

## 9. Vérifier l'installation

- `docker compose ps` affiche les services comme en cours d'exécution.
- La page s'ouvre en HTTPS et la connexion fonctionne.
- Un email de test arrive, avec une signature valide dans le client de messagerie.
- Sous **Compte et infos**, **Sauvegardes**, la dernière sauvegarde est affichée une fois que le script de sauvegarde a été exécuté.

En cas de problème, voir [Troubleshooting](../../troubleshooting.md).

## Suite

Poursuivez avec le [Guide d'administration](guide-d-administration.md).
