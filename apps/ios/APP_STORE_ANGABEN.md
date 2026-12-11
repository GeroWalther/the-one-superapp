# TheONE SUPER APP: Angaben für App Store Connect

Stand: 8. Dezember 2026. Diese Angaben passen zu dem, was die App und der Server tatsächlich tun (siehe `TheONE/PrivacyInfo.xcprivacy` und die Datenschutzerklärung auf der Webseite, Abschnitt 11). Wenn sich eine Funktion ändert, bitte beides mit anpassen.

## 1. App-Datenschutz („App Privacy“)

**Tracking:** Nein. Die App nutzt keine Werbung, keine Werbe-ID und keine Analysedienste Dritter.

Für jede der folgenden Datenarten in App Store Connect angeben:
**Erhoben: Ja · Zweck: App-Funktionalität · Mit der Identität verknüpft: Ja · Für Tracking: Nein**

| Kategorie in App Store Connect | Datenart | Wofür in TheONE |
|---|---|---|
| Kontaktinformationen | Name | Konto, Anzeige im Profil und in Nachrichten |
| Kontaktinformationen | E-Mail-Adresse | Konto, Anmeldung |
| Kontaktinformationen | Telefonnummer | Konto |
| Identifikatoren | Benutzer-ID | Konto, Anmeldung |
| Gesundheit und Fitness | Gesundheit | TheONE SKIN SCAN und TheONE BODY SCAN Ergebnisse (bei BODY SCAN auch Gewicht und Taille, wenn eingegeben), TheONE LONGEVITY, TheONE AGE, Gesundheitskarte für TheONE SOS (Allergien, Medikamente, Vorerkrankungen, Blutgruppe) |
| Standort | Genauer Standort | Nur wenn das Mitglied TheONE SOS sendet: der Ort geht an die Partnerklinik und wird mit dem SOS gespeichert |
| Kontakte | Kontakte | Notfallkontakte für TheONE SOS (Name und Mobilnummer), vom Mitglied selbst eingetragen |
| Sensible Informationen | Sensible Informationen | TheONE MATCH (gesuchtes Geschlecht, daraus kann die sexuelle Orientierung hervorgehen) |
| Benutzerinhalte | Fotos oder Videos | Fotos im TheONE MATCH Profil |
| Benutzerinhalte | E-Mails oder Textnachrichten | Nachrichten an Mitglieder und Geschäftspartner |
| Benutzerinhalte | Andere Benutzerinhalte | Gespräche mit TheONE POWER AI, Anfragen, Pläne, Immobilienwünsche, Meldungen, Termine und Aufgaben in TheONE OFFICE |

Zusätzlich:
**Standort, Ungefährer Standort · Erhoben: Ja · Zweck: App-Funktionalität · Mit der Identität verknüpft: Nein · Für Tracking: Nein** (nur für das Wetter, auf etwa 1 km gerundet, wird nicht gespeichert)

**Nicht erhoben** (in App Store Connect nicht ankreuzen): das Adressbuch des iPhones (die Suche läuft nur auf dem iPhone; gespeichert werden nur die Notfallkontakte, die das Mitglied selbst einträgt, siehe oben), gescannte Dokumente (bleiben als PDF auf dem iPhone), Kalender und Erinnerungen des iPhones (die App schreibt nur ihre eigenen Einträge hinein, liest nichts aus), Audiodaten (Spracherkennung auf dem Gerät), Finanzinformationen und Kaufverlauf (Bezahlung läuft nicht über die App), Browser- und Suchverlauf, Nutzungsdaten, Diagnosedaten.

Das Gesichtsfoto beim TheONE SKIN SCAN wird nur für die Analyse übertragen und nicht gespeichert. Nach Apples Definition gilt es deshalb nicht als „erhoben“. Gespeichert werden nur die Ergebnisse (oben unter Gesundheit). Dasselbe gilt für das Körperfoto beim TheONE BODY SCAN: Es wird nur für die Auswertung übertragen, nicht gespeichert, und bleibt für den Vorher und Nachher Vergleich nur verschlüsselt auf dem iPhone.

## 2. Altersfreigabe 18+

Im Fragebogen zur Altersfreigabe ehrlich antworten, vor allem:
- Nachrichten und Chats zwischen Nutzern: **Ja**
- Von Nutzern erstellte Inhalte: **Ja** (Profile und Fotos in TheONE MATCH)
- Medizinische oder gesundheitliche Inhalte: **gelegentlich / leicht** (Hautanalyse, Lebensstil, mit Hinweis „ersetzt keine ärztliche Beratung“)
- Uneingeschränkter Internetzugang: **Nein**
- Glücksspiel, Gewalt, Alkohol, Sexualität: **Nein**

Danach die Altersfreigabe auf **18+** setzen. App Store Connect bietet dafür an, eine höhere Freigabe zu wählen als die berechnete. Begründung: TheONE MATCH verbindet Erwachsene für Beziehungen, und TheONE ist nur für Mitglieder ab 18 Jahren. Die App selbst lässt ein MATCH Profil nur mit einem Geburtsjahr von mindestens 18 Jahren zu.

## 3. Links

- Datenschutzerklärung: https://www.theone-superapp.com/de/privacy (Englisch: /en/privacy)
- Impressum: https://www.theone-superapp.com/de/imprint
- Support: https://www.theone-superapp.com/de oder info@theone-superapp.com

In der App unter **Profil**: Blockierte Mitglieder, Datenschutz, Impressum, Abmelden, Konto löschen.

## 4. Hinweise für die App-Prüfung („Notes for Review“, auf Englisch einfügen)

```
TheONE is a private membership service for members and for businesses (clinics, hotels, practices). Membership is by application or invitation only. On the sign in screen, "Apply as a member" and "Apply as a business partner" open an application form inside the app; it does not create an account. Every application is reviewed personally by our team, who reply by email. The app has no purchases and does not link to or mention any payment outside the app.

Demo account: username ___________  password ___________

User safety (Guideline 1.2): in TheONE MATCH every suggestion has "Report or block" below the answer buttons, and every chat has the same menu in the top right corner. Reporting also blocks the member. Reports go to our team by email and are reviewed within 24 hours. Blocked members can be seen and unblocked under Profile, Blocked members.

Account deletion (Guideline 5.1.1(v)): Profile, Delete account. This deletes the account and all its data on our servers and ends the membership.

Health (Guideline 1.4.1): TheONE SKIN SCAN, TheONE BODY SCAN (no body fat estimate, no judgement of weight, fitted sports clothing required), TheONE LONGEVITY, TheONE AGE and TheONE HEALTH state that they do not replace advice from a doctor.

Age rating 18+: TheONE MATCH connects adults for relationships; members must be 18 or older.
```

## 5. Was noch fehlt, bevor die App eingereicht werden kann

- **Demo-Konto für Apple anlegen** (normales aktives Mitglied mit etwas Inhalt, ohne echte Daten) und oben eintragen.
- Die Änderungen dieses Pull Requests auf der Webseite live schalten (Datenschutzerklärung Abschnitt 11, Melden und Blockieren, Konto löschen über die Schnittstelle, Bewerbungen aus der App).
- Optional: in Vercel `REPORTS_EMAIL` setzen, falls Meldungen nicht an info@theone-superapp.com gehen sollen.
- Screenshots und App-Beschreibung für den App Store.
