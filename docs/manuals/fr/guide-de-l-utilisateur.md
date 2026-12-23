# Guide de l'utilisateur

[English](../user-guide.md) · [Deutsch](../de/benutzerhandbuch.md) · **Français**

Les pages de détail liées sont en anglais.

Destiné aux organisateurs qui travaillent dans EventLetter : contacts, newsletters, événements, sondages de dates et exports. Les invités et les membres n'ont pas besoin de compte ; ils répondent via un lien personnel dans leur email.

Autres manuels : [Guide d'installation](guide-d-installation.md) ·
[Guide d'administration](guide-d-administration.md)

Vous pouvez tout essayer dans la démo en ligne sur <https://demo.eventletter.org> (données fictives uniquement, réinitialisées toutes les trois heures).

## 1. Se connecter et s'orienter

- Connectez-vous avec le compte créé par votre administrateur. Activez l'authentification à deux facteurs ou une clé d'accès (passkey) dans votre compte ([Two-factor sign-in](../../two-factor.md)). Une clé d'accès enregistrée sur votre appareil permet aussi de vous connecter sans adresse e-mail ni mot de passe. Quand vous activez l'authentification à deux facteurs, dix codes de récupération sont affichés une seule fois : choisissez **Télécharger en PDF**, imprimez-les ou conservez-les dans votre gestionnaire de mots de passe. Le fichier PDF n'est pas chiffré, rangez-le en lieu sûr.
- La **page d'accueil** d'un projet affiche le prochain événement avec ses réponses, les trois tâches habituelles et les dernières actions. Le jour d'un événement, celui-ci apparaît en premier, avec **Noter les présences**. L'interface suit le réglage clair ou sombre de votre appareil tant que vous n'avez pas fait de choix.
- Ce que vous pouvez faire dépend de votre rôle dans le projet : Responsable, Édition, Aide ou Lecture ([Roles](../../roles.md)).
- **Recherche** dans le menu latéral trouve les événements, les sondages et les campagnes par e-mail par titre, objet ou lieu.

## 2. Contacts et groupes

- Importez la liste des membres à partir d'un fichier CSV. Réimportez après des modifications plutôt que de modifier à la main à deux endroits.
- Placez les informations supplémentaires, telles que la fonction au comité ou la section, dans les données personnalisées d'un contact. Les groupes (segments) peuvent filtrer selon ces données.
- Nommez les groupes d'après les personnes qu'ils contiennent, par exemple « Comité », et non d'après un événement précis.
- Les contacts et sondages supprimés restent 30 jours dans la [corbeille](../../trash.md).

## 3. Newsletters

1. Créez une campagne, rédigez-la dans l'éditeur et choisissez un groupe (segment).
2. Utilisez les [modèles de campagne](../../content-templates.md) pour les textes que vous envoyez régulièrement.
3. Saluez les personnes par leur nom : les boutons **Prénom**, **Nom complet** et **Adresse e-mail** sous l'objet insèrent des [champs personnalisés](../../content-templates.md#placeholders-for-the-contact) tels que `%Prénom%`.
4. **Insérer un événement** ajoute un événement à venir sous forme de texte ([détails](../../events.md#event-in-a-newsletter)), **Insérer un sondage** ajoute un sondage ([détails](../../polls.md#poll-in-a-newsletter)). Le texte ne change pas si l'événement ou le sondage change ensuite.
5. Ajoutez des [pièces jointes PDF](../../campaign-attachments.md), par exemple un ordre du jour.
6. Envoyez-vous un email de test. Choisissez ensuite **Envoyer & programmer** : un récapitulatif indique l'expéditeur, les destinataires et qui du groupe n'est pas inclus, l'objet, le contenu, les pièces jointes et le moment, et signale les champs inconnus ainsi que les événements ou sondages modifiés. Si quelque chose y a changé entre-temps, rien n'est envoyé tant que vous n'avez pas vérifié les lignes marquées et confirmé à nouveau.
7. Vous avez oublié quelqu'un ? [Envoyez ensuite la campagne à d'autres destinataires](../../campaign-resend.md) ; les personnes qui l'ont déjà reçue sont exclues.

Les [dossiers](../../dossiers.md) regroupent les emails, événements et sondages qui vont ensemble, par exemple tout ce qui concerne une assemblée générale.

## 4. Événements

Un événement comporte un type, une date, un lieu, un mode de réponse et des invitations ([Events](../../events.md)).

1. Commencez par un **type d'événement** (Type d’événement), par exemple « Réunion mensuelle ». Il contient le mode de réponse, les délais, les rappels, l'expéditeur et le modèle des nouveaux événements.
2. Choisissez le mode de réponse en connaissance de cause : *opt-out* (présence attendue sauf refus) convient aux réunions régulières, *opt-in* et *réponse explicite* conviennent aux réceptions et aux voyages. Un court texte à côté du choix indique qui compte comme participant.
3. Utilisez **Aperçu**, **Email de test** (Test email) et **Vérifier avant l'envoi** avant l'envoi des invitations.
4. Envoyez les invitations. Chaque personne reçoit un lien de réponse personnel et un fichier de calendrier (`event.ics`). Le fichier d'une mise à jour déplace l'entrée, celui d'une annulation la marque comme annulée.
5. Suivez les réponses sur la liste des participants. Les rappels partent comme configuré.
6. Lors de l'événement, enregistrez les **présences**. **À noter** affiche les personnes prévues sans entrée ([Attendance](../../events.md#attendance)).

Le formulaire d'un événement est divisé en sections, avec des liens vers chacune. Après un enregistrement qui a échoué, une ligne en haut indique les sections à vérifier.

Également disponibles : l'[inscription ouverte](../../events.md#open-registration) avec confirmation par email, places limitées, invités et liste d'attente, les événements récurrents et un message aux participants.

## 5. Sondages de dates, votes, choix et listes de bénévoles

Les [sondages](../../polls.md) posent une question aux contacts invités. Le type se choisit une seule fois :

| Type | À utiliser pour |
|---|---|
| Sondage de dates (Date poll) | Trouver une date : Oui, Si nécessaire (désactivable) ou Non pour jusqu'à 20 dates |
| Vote | Recueillir oui, non ou abstention |
| Choix | Laisser les personnes choisir un ou plusieurs textes |
| Liste de bénévoles | S'inscrire à des tâches ou à des permanences avec un nombre de places limité |

Les invitations, liens personnels, rappels, clôture et archivage fonctionnent de la même manière pour les quatre types. Les sondages peuvent être anonymes : le résultat n'apparaît alors qu'après la clôture et à partir de trois réponses, et les places ne peuvent pas être limitées. Les résultats peuvent être exportés en CSV.

Les noms et les réponses ne sont pas conservés indéfiniment. Sous **Paramètres du projet → Données**, le champ **Mois avant la suppression des noms et des réponses d’un sondage** fixe un délai de 1 à 120 mois. Les nouveaux projets commencent avec 12 mois ; un projet qui existait déjà n'a pas de délai tant que vous n'en saisissez pas. Le titre, la date choisie et les chiffres restent ([détails](../../polls.md#how-long-answers-are-kept)).

À la fin de la page d'un sondage, l'[historique des modifications](../../polls.md#change-history) montre ce que les organisateurs ont fait, sans rien sur les réponses.

Pour les sondages de dates :

- Pendant la réponse, la page indique combien de dates ont déjà reçu une réponse. Les dates laissées ouvertes sont enregistrées comme Non.
- La page du sondage nomme la meilleure date et [explique pourquoi](../../polls.md#why-a-date-is-the-best).
- Pour les personnes qui ne sont pas dans vos contacts, choisissez **Toute personne ayant le lien** sous **Qui peut répondre ?**. Vous transmettez un seul lien, les personnes répondent avec un nom ou des initiales, et seuls les organisateurs voient les réponses une par une. Le projet doit d'abord avoir des réglages de confidentialité complets, avec un lien vers la déclaration de protection des données. Les réponses sont supprimées 30 jours après la fin, sauf si vous fixez un autre délai ([Open date polls](../../polls.md#open-date-polls)).
- Les personnes invitées peuvent comparer les dates avec leur propre agenda, si l'instance l'a activé et si les informations de protection des données du projet sont complètes ([détails](../../polls.md#comparing-with-ones-own-calendar)).

Pour les quatre types :

- **Lien de la réunion en ligne** figure dans les emails et dans le fichier de calendrier. Les événements ont le même champ ([Online meeting](../../events.md#online-meeting)).
- **Informer les responsables des nouvelles réponses par e-mail** envoie un email aux responsables du projet, au plus une fois par heure ([détails](../../polls.md#email-about-new-answers)).

## 6. Exports et rapports

Les [exports](../../exports.md) fournissent des chiffres en CSV et XLSX et l'archive en PDF. Les listes de personnes ne sont disponibles que là où l'instance et le projet les autorisent, et elles sont consignées dans le journal des exports.

## 7. Votre apparence et votre langue

Les administrateurs définissent le logo, les couleurs et les polices par projet ([Theming](../../theming.md)). Les écrans et les pages destinées aux membres sont disponibles en anglais, en allemand, en français et en luxembourgeois ; l’éditeur visuel reste en anglais pour le luxembourgeois.

## 8. Bonnes pratiques

Les [Tips](../../tips.md) rassemblent des conseils sur les contacts, les événements, la protection des données et l'apparence de vos emails. En bref : essayez tout d'abord sur une instance de test, envoyez-vous un email de test, tenez la liste des membres à un seul endroit et consignez qui peut voir quoi.

## 9. Aide

Si quelque chose ne fonctionne pas, adressez-vous à votre administrateur. Il trouvera de l'aide dans la page [Troubleshooting](../../troubleshooting.md). L'éditeur de newsletters, les contacts et les formulaires suivent la [documentation de Keila](https://www.keila.io/docs/).
