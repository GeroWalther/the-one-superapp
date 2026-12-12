/**
 * Legal pages: imprint, privacy policy, giveaway terms, in German and English.
 *
 * Kept as structured data rather than in the message files: these are long
 * documents read top to bottom, and keeping each one whole in one place is what
 * lets a lawyer review it without hunting through translation keys.
 *
 * The privacy policy describes what this codebase actually does — the services
 * it calls, the cookies it sets, the cookieless analytics — so it has to be
 * revisited whenever one of those changes.
 */

export type LegalBlock =
  | string
  | { list: string[] }
  | { lines: string[] }
  | { link: { path: string; label: string } };

export type LegalDocument = {
  title: string;
  intro?: string;
  sections: { heading: string; blocks: LegalBlock[] }[];
  updated: string;
};

type Locale = "de" | "en";

const COMPANY = {
  name: "TheONE GLOBAL",
  street: "Joaquin Fuster 269",
  city: "07007 Palma de Mallorca",
  taxId: "ESX5155070B",
  email: "info@theone-superapp.com",
};

const UPDATED = { de: "Stand: Dezember 2026", en: "Last updated: December 2026" };

/* ------------------------------------------------------------------------ */
/* Imprint                                                                   */
/* ------------------------------------------------------------------------ */

const imprint: Record<Locale, LegalDocument> = {
  de: {
    title: "Impressum",
    sections: [
      {
        heading: "Angaben zum Anbieter",
        blocks: [
          {
            lines: [
              COMPANY.name,
              COMPANY.street,
              COMPANY.city,
              "Spanien",
            ],
          },
          `Umsatzsteueridentifikationsnummer (VAT-ID): ${COMPANY.taxId}`,
          `E-Mail: ${COMPANY.email}`,
        ],
      },
      {
        heading: "Verbraucherstreitbeilegung",
        blocks: [
          "Wir sind nicht bereit und nicht verpflichtet, an Streitbeilegungsverfahren vor einer Verbraucherschlichtungsstelle teilzunehmen.",
        ],
      },
      {
        heading: "Haftung für Inhalte",
        blocks: [
          "Die Inhalte dieser Website wurden mit größter Sorgfalt erstellt. Für die Richtigkeit, Vollständigkeit und Aktualität der Inhalte können wir jedoch keine Gewähr übernehmen. Sobald uns eine Rechtsverletzung bekannt wird, entfernen wir die betreffenden Inhalte umgehend.",
        ],
      },
      {
        heading: "Haftung für Links",
        blocks: [
          "Diese Website kann Links zu externen Websites Dritter enthalten, auf deren Inhalte wir keinen Einfluss haben. Für diese Inhalte ist stets der jeweilige Anbieter verantwortlich.",
        ],
      },
      {
        heading: "Urheberrecht",
        blocks: [
          "Die Inhalte und Werke auf dieser Website, insbesondere Texte, Grafiken und Bilder, sind urheberrechtlich geschützt. Jede Verwertung außerhalb der Grenzen des Urheberrechts bedarf unserer vorherigen schriftlichen Zustimmung.",
        ],
      },
    ],
    updated: UPDATED.de,
  },
  en: {
    title: "Imprint",
    sections: [
      {
        heading: "Provider",
        blocks: [
          { lines: [COMPANY.name, COMPANY.street, COMPANY.city, "Spain"] },
          `VAT-ID: ${COMPANY.taxId}`,
          `Email: ${COMPANY.email}`,
        ],
      },
      {
        heading: "Consumer dispute resolution",
        blocks: [
          "We are neither willing nor obliged to take part in dispute resolution proceedings before a consumer arbitration board.",
        ],
      },
      {
        heading: "Liability for content",
        blocks: [
          "The content of this website has been prepared with the greatest care. We cannot, however, guarantee that it is accurate, complete or up to date. As soon as we become aware of an infringement, we will remove the content concerned without delay.",
        ],
      },
      {
        heading: "Liability for links",
        blocks: [
          "This website may contain links to external third-party websites over whose content we have no control. The respective provider is always responsible for that content.",
        ],
      },
      {
        heading: "Copyright",
        blocks: [
          "The content and works on this website, in particular texts, graphics and images, are protected by copyright. Any use beyond the limits of copyright law requires our prior written consent.",
        ],
      },
    ],
    updated: UPDATED.en,
  },
};

/* ------------------------------------------------------------------------ */
/* Privacy policy                                                            */
/* ------------------------------------------------------------------------ */

const privacy: Record<Locale, LegalDocument> = {
  de: {
    title: "Datenschutzerklärung",
    intro:
      "Der Schutz Ihrer persönlichen Daten ist uns wichtig. Hier erfahren Sie, welche Daten wir erheben, wofür wir sie verwenden und welche Rechte Sie haben.",
    sections: [
      {
        heading: "1. Verantwortlicher",
        blocks: [
          "Verantwortlich für die Datenverarbeitung auf dieser Website im Sinne der Datenschutz-Grundverordnung (DSGVO) ist:",
          { lines: [COMPANY.name, COMPANY.street, COMPANY.city, "Spanien"] },
          `Umsatzsteueridentifikationsnummer (VAT-ID): ${COMPANY.taxId}`,
          `E-Mail: ${COMPANY.email}`,
        ],
      },
      {
        heading: "2. Hosting",
        blocks: [
          "Diese Website wird bei Vercel Inc., 440 N Barranca Ave #4133, Covina, CA 91723, USA, betrieben. Beim Aufruf der Website verarbeitet Vercel technisch notwendige Daten wie IP-Adresse, Datum und Uhrzeit des Zugriffs, aufgerufene Seite und Browsertyp, um die Website auszuliefern und vor Missbrauch zu schützen.",
          "Rechtsgrundlage ist unser berechtigtes Interesse an einem sicheren und zuverlässigen Betrieb (Art. 6 Abs. 1 lit. f DSGVO). Die Übermittlung in die USA erfolgt auf Grundlage des EU-US Data Privacy Framework bzw. der EU-Standardvertragsklauseln.",
        ],
      },
      {
        heading: "3. Cookies",
        blocks: [
          "Wir verwenden ausschließlich technisch notwendige Cookies und keine Cookies zu Werbe- oder Analysezwecken:",
          {
            list: [
              "Sitzungs-Cookie: hält Sie nach der Anmeldung in Ihrem Konto angemeldet. Es ist verschlüsselt und wird nach spätestens 7 Tagen oder beim Abmelden gelöscht.",
              "Sprach-Cookie: merkt sich, ob Sie die Website auf Deutsch oder Englisch nutzen.",
            ],
          },
          "Für diese Cookies ist keine Einwilligung erforderlich, da sie für die Funktion der Website notwendig sind.",
        ],
      },
      {
        heading: "4. Besucherstatistik ohne Cookies",
        blocks: [
          "Um zu verstehen, wie unsere Website genutzt wird, erfassen wir eine eigene, cookielose Statistik. Dabei werden die aufgerufene Seite, die verweisende Website, Kampagnenparameter (z. B. utm_source), Gerätetyp sowie Land und Stadt erfasst, die unser Hosting-Anbieter aus der IP-Adresse ableitet.",
          "Ihre IP-Adresse wird dabei nicht gespeichert. Zur Zählung eindeutiger Besuche bilden wir aus IP-Adresse und Browserkennung einen verschlüsselten, täglich wechselnden Wert, aus dem sich Ihre Person nicht ermitteln lässt. Auf Ihrem Gerät wird nichts gespeichert.",
          "Rechtsgrundlage ist unser berechtigtes Interesse an der Verbesserung unseres Angebots (Art. 6 Abs. 1 lit. f DSGVO).",
        ],
      },
      {
        heading: "5. Bewerbung als Mitglied oder Geschäftspartner",
        blocks: [
          "Wenn Sie sich bei TheONE bewerben, verarbeiten wir die Angaben aus dem Bewerbungsformular, insbesondere:",
          {
            list: [
              "als Mitglied: Name, E-Mail-Adresse, Telefonnummer, Geburtsdatum, Land und Stadt sowie Ihre Angaben zu Interessen, Zielen und weiteren Wünschen",
              "als Geschäftspartner: Firmen- und Markenname, Branche, Teamgröße, Adresse, Website, Name von Inhaber und Ansprechperson, E-Mail-Adresse, Telefonnummer, Beschreibung der Leistungen und Zielgruppe sowie hochgeladene Bilder",
            ],
          },
          "Wir verwenden diese Daten, um Ihre Bewerbung zu prüfen, Sie zu kontaktieren und im Fall einer Zusage Ihr Konto einzurichten. Rechtsgrundlage ist die Durchführung vorvertraglicher Maßnahmen (Art. 6 Abs. 1 lit. b DSGVO).",
          "Wird eine Bewerbung abgelehnt, speichern wir E-Mail-Adresse und Telefonnummer ausschließlich in verschlüsselter (gehashter) Form, um wiederholte Bewerbungen zu erkennen.",
        ],
      },
      {
        heading: "6. Kundenkonto",
        blocks: [
          "Nach einer Zusage legen Sie ein Konto mit Benutzername und Passwort an. Das Passwort wird nur verschlüsselt gespeichert. Wir verarbeiten Ihre Kontodaten, um Ihnen den Zugang zu TheONE und die vereinbarten Leistungen bereitzustellen (Art. 6 Abs. 1 lit. b DSGVO).",
        ],
      },
      {
        heading: "7. Datenbank",
        blocks: [
          "Bewerbungs- und Kontodaten werden in einer Datenbank des Anbieters MongoDB, Inc., 1633 Broadway, New York, NY 10019, USA, gespeichert. Hochgeladene Bilder von Geschäftspartnern speichern wir bei Vercel (Vercel Blob). Für Übermittlungen in die USA gelten das EU-US Data Privacy Framework bzw. die EU-Standardvertragsklauseln.",
        ],
      },
      {
        heading: "8. E-Mail-Versand",
        blocks: [
          "Für den Versand von E-Mails, etwa Eingangsbestätigungen, Zusagen, Aktivierungslinks und Benachrichtigungen, nutzen wir den Dienst Resend (Resend, Inc., USA). Dabei werden Ihre E-Mail-Adresse und der Inhalt der Nachricht verarbeitet (Art. 6 Abs. 1 lit. b DSGVO).",
        ],
      },
      {
        heading: "9. Zahlungsabwicklung",
        blocks: [
          "Zahlungen für Mitgliedschaften und Partnerschaften wickeln wir über Stripe ab (Stripe Payments Europe, Ltd., 1 Grand Canal Street Lower, Dublin 2, Irland). Ihre Zahlungsdaten, etwa Kartendaten, gibt Stripe nicht an uns weiter; wir erhalten nur die Informationen, die zur Zuordnung der Zahlung nötig sind. Rechtsgrundlage ist die Vertragserfüllung (Art. 6 Abs. 1 lit. b DSGVO). Weitere Informationen finden Sie in der Datenschutzerklärung von Stripe.",
        ],
      },
      {
        heading: "10. TheONE POWER AI",
        blocks: [
          "Wenn Sie den KI-Assistenten TheONE POWER AI nutzen, werden Ihre Nachrichten zur Beantwortung an den Anbieter Anthropic, PBC, 548 Market St, San Francisco, CA 94104, USA, übermittelt und dort verarbeitet. Nach Angaben von Anthropic werden über die Schnittstelle übermittelte Daten nicht zum Training von KI-Modellen verwendet. Rechtsgrundlage ist die Vertragserfüllung (Art. 6 Abs. 1 lit. b DSGVO). Bitte geben Sie im Chat keine besonders sensiblen Daten ein, die für Ihre Anfrage nicht nötig sind.",
        ],
      },
      {
        heading: "11. TheONE SUPER APP",
        blocks: [
          "In der App TheONE SUPER APP für iPhone verarbeiten wir zusätzlich die folgenden Daten. Die App verwendet keine Werbung, kein Tracking und keine Analysedienste Dritter.",
          {
            list: [
              "Anmeldung: Ihre Kontodaten (Name, Benutzername, E-Mail-Adresse, Telefonnummer) und ein Anmeldeschlüssel, der nur verschlüsselt im Schlüsselbund Ihres iPhones gespeichert wird.",
              "Profil: Stadt, Land, Interessen, Ziele und was Sie TheONE POWER AI über sich mitteilen, damit die Empfehlungen zu Ihnen passen.",
              "Gespräche mit TheONE POWER AI und gesprochene Antworten: Ihre Nachrichten werden zur Beantwortung an Anthropic übermittelt (siehe Abschnitt 10) und in Ihrem Konto gespeichert. Ihre Spracheingabe wird von der Spracherkennung Ihres iPhones ausschließlich direkt auf dem Gerät in Text umgewandelt; Ihre Stimme verlässt Ihr iPhone nicht und wird weder an Apple noch an andere übermittelt. Ist das für eine Sprache auf Ihrem iPhone nicht möglich, ist dort nur die Eingabe per Tastatur verfügbar. Für gesprochene Antworten übermitteln wir den Antworttext an ElevenLabs, Inc., USA; Ihre Stimme wird dabei nicht übermittelt.",
              "Gedächtnis von TheONE POWER AI: Was Sie TheONE POWER AI über sich erzählen und was auch später für Sie wichtig ist (zum Beispiel Vorlieben, Namen und Geburtstage Ihrer Familie, Allergien und Ernährung, Lieblingsorte, Ziele), speichert TheONE POWER AI als kurze Notizen in Ihrem Konto, höchstens 80, damit es Sie in jedem Gespräch persönlich unterstützen kann. Passwörter, Karten- und Kontonummern sowie Codes werden nie gespeichert. Sie können jederzeit fragen, was TheONE POWER AI über Sie weiß, und einzelne Notizen oder alle löschen lassen, indem Sie es einfach sagen (zum Beispiel „Vergiss das“ oder „Vergiss alles“). Die Notizen werden mit jeder Anfrage an Anthropic übermittelt (siehe Abschnitt 10) und mit Ihrem Konto gelöscht.",
              "Verträge und Dokumente für TheONE POWER AI: Wenn Sie TheONE POWER AI einen Vertrag, einen Brief oder ein anderes Dokument geben (gescannt, als PDF oder aus TheONE OFFICE), liest Ihr iPhone den Text direkt auf dem Gerät aus. Der Scan oder das PDF selbst bleibt auf Ihrem iPhone. Nur der Text wird zur Durchsicht an Anthropic übermittelt (siehe Abschnitt 10) und mit dem Gespräch in Ihrem Konto gespeichert, damit Sie später Fragen dazu stellen können. Er wird mit Ihrem Konto gelöscht. Die Durchsicht ist eine allgemeine Orientierung und keine Rechtsberatung im Einzelfall.",
              "Kamera und Fotos (TheONE SKIN SCAN): Ihr Gesichtsfoto wird nur für die Analyse an Anthropic übermittelt und von TheONE nicht gespeichert. Gespeichert werden nur die Ergebnisse (Bewertungen, Pflegeempfehlungen, Hinweise). Fotos für einen Vorher und Nachher Vergleich bleiben auf Ihrem iPhone, wenn Sie das wünschen.",
              "Körperfotos (TheONE BODY SCAN): Ihr Körperfoto wird nur für die Auswertung an Anthropic übermittelt und von TheONE nicht gespeichert. Gespeichert werden nur die Ergebnisse (Bewertungen, Plan, Hinweise) sowie Gewicht und Taillenumfang, wenn Sie diese eingeben. Die Fotos für den Vorher und Nachher Vergleich bleiben verschlüsselt auf Ihrem iPhone und werden mit Ihrem Konto gelöscht.",
              "TheONE SOS: Ihre Notfallkontakte (Name und Mobilnummer) und Ihre Gesundheitskarte (Allergien, Medikamente, Vorerkrankungen, Blutgruppe) speichern wir in Ihrem Konto. Wenn Sie TheONE SOS senden, übermitteln wir Ihren Standort, Ihre Nachricht und, nur wenn Sie das eingeschaltet haben, Ihre Gesundheitskarte an eine Partnerklinik von TheONE in Ihrer Nähe und benachrichtigen Ihre Notfallkontakte, die Mitglied bei TheONE sind. Kontakten ohne TheONE schreiben Sie selbst eine SMS von Ihrem iPhone. Jede Nutzung von TheONE SOS speichern wir mit Ort und Empfängern, damit Sie und die Klinik nachvollziehen können, wer erreicht wurde. Die örtliche Notrufnummer zeigt die App immer zuerst, auch ohne Internet.",
              "Gesundheits- und Lebensstildaten (TheONE LONGEVITY, TheONE AGE, TheONE SKIN SCAN, TheONE BODY SCAN): Ihre Antworten und Ergebnisse speichern wir in Ihrem Konto, um Ihnen Ihren Plan, Ihren Verlauf und passende Partner zu zeigen. Diese Funktionen geben eine Orientierung für Ihren Lebensstil und ersetzen keine ärztliche Beratung, Diagnose oder Behandlung.",
              "Blutwerte (TheONE LAB RESULTS): Wenn Sie in TheONE LONGEVITY einen Laborbefund hinzufügen (Foto, Scan oder PDF), liest Ihr iPhone den Text direkt auf dem Gerät aus. Das Foto oder PDF selbst bleibt auf Ihrem iPhone. Nur der Text wird zur Auswertung an Anthropic übermittelt (siehe Abschnitt 10). In Ihrem Konto speichern wir nur die Messwerte mit Einheit und Referenzbereich, das Datum der Blutentnahme und die Erklärungen, damit Sie den Verlauf über die Jahre sehen und TheONE POWER AI Sie dazu beraten kann. Namen, Geburtsdatum, Anschrift, Arzt und Labor aus dem Befund speichern wir nicht. Sie können jeden Befund in der App einzeln löschen; alle Befunde werden mit Ihrem Konto gelöscht. Die Auswertung ist eine Orientierung und ersetzt keine ärztliche Beurteilung.",
              "Vorsorge (TheONE PREVENTION): Für Ihren Vorsorgeplan speichern wir Ihr Geburtsjahr, ob Sie Frau oder Mann sind und an welchem Tag Sie eine Vorsorgeuntersuchung zuletzt gemacht haben. Erinnerungen trägt die App nur mit Ihrer Erlaubnis in die Erinnerungen Ihres iPhones ein. Die Ärzte und Kliniken im Vorsorgeplan sind Empfehlungen von TheONE; wir übermitteln ihnen keine Daten. Einen Termin vereinbaren Sie direkt bei ihnen.",
              "Fitnessplan (TheONE FITNESS): Für Ihren Trainingsplan speichern wir Ihre Angaben (Ziel, Trainingstage, Ort, Dauer, Ihre Hinweise) und den Plan in Ihrem Konto. Damit er zu Ihnen passt, nutzt TheONE POWER AI dafür Ihr Alter, Gewicht und Taillenumfang aus TheONE BODY SCAN, die Durchschnittswerte aus TheONE HEALTH und Blutwerte außerhalb des Referenzbereichs aus TheONE LAB RESULTS; diese Angaben werden zur Erstellung an Anthropic übermittelt (siehe Abschnitt 10). Der Plan ist ein Trainingsvorschlag und ersetzt keine ärztliche Beratung.",
              "TheONE HEALTH in TheONE LONGEVITY (Health-App Ihres iPhones): Nur wenn Sie es in der App erlauben, liest TheONE aus der Health-App Ihres iPhones Ihren Schlaf, Ihre Schritte, Ihren Ruhepuls, Ihre Herzfrequenzvariabilität und Ihre VO2max. Die einzelnen Messungen bleiben auf Ihrem iPhone. An TheONE übermittelt und in Ihrem Konto gespeichert werden nur Durchschnittswerte der letzten 7 und 30 Tage, damit TheONE POWER AI Sie mit echten Werten beraten kann; für die Antwort im Gespräch werden sie an Anthropic übermittelt (siehe Abschnitt 10). Daten aus der Health-App verwenden wir nie für Werbung und geben sie nicht an Dritte weiter oder verkaufen sie. Sie können den Zugriff jederzeit in der App Health oder in den Einstellungen Ihres iPhones beenden; die gespeicherten Durchschnittswerte löschen Sie in TheONE LONGEVITY oder mit Ihrem Konto.",
              "TheONE MATCH: Ihr MATCH Profil (Vorname, Geburtsjahr, Geschlecht und gesuchtes Geschlecht, Größe, Aussehen, Beruf, Stadt, Hobbys, Absicht, Ihr Text, Ihre Wünsche) und Ihre Fotos. Die Fotos speichern wir bei Vercel (Vercel Blob). Andere Mitglieder, die zu Ihnen passen, sehen Vornamen, Alter, Stadt, Beruf, Ihre Angaben, Ihren Text und Ihre Fotos, nie Ihren Nachnamen oder Ihre Kontaktdaten. Gespeichert werden auch Ihre Antworten auf Vorschläge. MATCH ist nur für Personen ab 18 Jahren.",
              "Nachrichten: Nachrichten an andere Mitglieder und an Geschäftspartner werden gespeichert und dem Empfänger angezeigt. Ist eine Nachricht in einer anderen Sprache geschrieben, wird sie zur Übersetzung an Anthropic übermittelt.",
              "Anfragen an Geschäftspartner: Wenn Sie über die App einen Termin oder ein Angebot anfragen, erhält der jeweilige Geschäftspartner Ihren Namen und Ihre Anfrage, damit er Ihnen antworten kann.",
              "Melden und Blockieren: Wenn Sie ein Mitglied melden oder blockieren, speichern wir dies mit dem Grund und Ihrem Hinweis. Meldungen prüft das TheONE Team innerhalb von 24 Stunden.",
              "Standort: Nur wenn Sie es erlauben, nutzt die App Ihren ungefähren Standort für das Wetter. Die auf etwa einen Kilometer gerundeten Koordinaten übermitteln wir ohne Bezug zu Ihrem Konto an das Norwegische Meteorologische Institut (MET Norway) und speichern sie nicht. Fragen Sie TheONE POWER AI nach dem Wetter in einer Stadt, übermitteln wir nur den Namen der Stadt ohne Bezug zu Ihrem Konto an Open-Meteo (open-meteo.com), um ihre Lage zu finden.",
              "Kontakte: Nur wenn Sie TheONE POWER AI bitten, eine E-Mail an eine Person zu schreiben, sucht die App deren E-Mail-Adresse in den Kontakten auf Ihrem iPhone. Ihre Kontakte werden nicht an uns übermittelt.",
              "TheONE OFFICE: Termine und Aufgaben, die Sie selbst oder TheONE POWER AI für Sie eintragen (Titel, Zeit, Ort, Notizen, Erinnerung, Zeitzone), speichern wir zu Ihrem Konto, damit TheONE POWER AI Sie daran erinnern und sie verwalten kann. Nur wenn Sie es erlauben, schreibt die App diese Einträge zusätzlich in einen Kalender und eine Erinnerungsliste namens „TheONE“ auf Ihrem iPhone. Ihre übrigen Kalender und Erinnerungen werden nicht an uns übermittelt.",
              "Dokumente: Belege und Briefe, die Sie in der App fotografieren oder scannen, werden auf Ihrem iPhone zu einem PDF und bleiben dort gespeichert. Sie werden nicht an uns übermittelt. Hängen Sie ein Dokument an eine E-Mail, versenden Sie diese selbst über Ihre Mail-App.",
            ],
          },
          "Rechtsgrundlage ist die Vertragserfüllung (Art. 6 Abs. 1 lit. b DSGVO). Soweit Gesundheitsdaten oder Angaben verarbeitet werden, aus denen sich Ihre sexuelle Orientierung ergeben kann (TheONE SKIN SCAN, TheONE BODY SCAN, TheONE SOS, TheONE LONGEVITY mit TheONE LAB RESULTS, TheONE PREVENTION, TheONE HEALTH (Health-App Ihres iPhones) und TheONE FITNESS, TheONE AGE, TheONE MATCH, das Gedächtnis von TheONE POWER AI), ist Rechtsgrundlage Ihre ausdrückliche Einwilligung (Art. 9 Abs. 2 lit. a DSGVO), die Sie mit dem Start der jeweiligen Funktion oder, beim Gedächtnis, mit dem Erzählen erteilen und jederzeit mit Wirkung für die Zukunft widerrufen können. Wenn Sie TheONE SOS senden und Ihre Einwilligung nicht erteilen können, schützt die Übermittlung Ihre lebenswichtigen Interessen (Art. 9 Abs. 2 lit. c DSGVO). Für Melden und Blockieren ist es unser berechtigtes Interesse an der Sicherheit unserer Mitglieder (Art. 6 Abs. 1 lit. f DSGVO).",
          "Konto löschen: Sie können Ihr Konto jederzeit selbst in der App löschen (Profil, Konto löschen). Dabei werden Ihr Konto und alle zugehörigen Daten gelöscht, auch Gespräche, Ergebnisse, Ihr MATCH Profil mit Fotos und Ihre Nachrichten, und eine laufende Mitgliedschaft wird beendet. Rechnungsdaten bewahrt unser Zahlungsdienstleister so lange auf, wie es gesetzlich vorgeschrieben ist.",
        ],
      },
      {
        heading: "12. Weihnachtsverlosung",
        blocks: [
          "Für die Teilnahme an der Weihnachtsverlosung verwenden wir die Daten Ihrer Bewerbung, um die Verlosung durchzuführen und die Gewinner per E-Mail zu benachrichtigen. Eine Weitergabe an Dritte zu Werbezwecken erfolgt nicht.",
          { link: { path: "giveaway-terms", label: "Teilnahmebedingungen der Weihnachtsverlosung" } },
        ],
      },
      {
        heading: "13. Speicherdauer",
        blocks: [
          "Wir speichern personenbezogene Daten nur so lange, wie es für den jeweiligen Zweck erforderlich ist oder gesetzliche Aufbewahrungspflichten bestehen, etwa steuerrechtliche Pflichten für Rechnungsdaten. Danach werden die Daten gelöscht.",
        ],
      },
      {
        heading: "14. Ihre Rechte",
        blocks: [
          "Sie haben jederzeit das Recht auf:",
          {
            list: [
              "Auskunft über Ihre gespeicherten Daten (Art. 15 DSGVO)",
              "Berichtigung unrichtiger Daten (Art. 16 DSGVO)",
              "Löschung Ihrer Daten (Art. 17 DSGVO)",
              "Einschränkung der Verarbeitung (Art. 18 DSGVO)",
              "Datenübertragbarkeit (Art. 20 DSGVO)",
              "Widerspruch gegen Verarbeitungen auf Grundlage berechtigter Interessen (Art. 21 DSGVO)",
            ],
          },
          `Wenden Sie sich dazu bitte an ${COMPANY.email}.`,
          "Sie haben außerdem das Recht, sich bei einer Datenschutz-Aufsichtsbehörde zu beschweren, in Spanien bei der Agencia Española de Protección de Datos (www.aepd.es).",
        ],
      },
      {
        heading: "15. Änderungen",
        blocks: [
          "Wir passen diese Datenschutzerklärung an, wenn sich unser Angebot oder die rechtlichen Anforderungen ändern. Es gilt die jeweils auf dieser Seite veröffentlichte Fassung.",
        ],
      },
    ],
    updated: UPDATED.de,
  },
  en: {
    title: "Privacy Policy",
    intro:
      "Protecting your personal data matters to us. This page explains what data we collect, what we use it for and what rights you have.",
    sections: [
      {
        heading: "1. Controller",
        blocks: [
          "The controller responsible for data processing on this website within the meaning of the General Data Protection Regulation (GDPR) is:",
          { lines: [COMPANY.name, COMPANY.street, COMPANY.city, "Spain"] },
          `VAT-ID: ${COMPANY.taxId}`,
          `Email: ${COMPANY.email}`,
        ],
      },
      {
        heading: "2. Hosting",
        blocks: [
          "This website is hosted by Vercel Inc., 440 N Barranca Ave #4133, Covina, CA 91723, USA. When you visit the website, Vercel processes technically necessary data such as your IP address, the date and time of access, the page requested and your browser type, in order to deliver the website and protect it against misuse.",
          "The legal basis is our legitimate interest in secure and reliable operation (Art. 6(1)(f) GDPR). Transfers to the USA are based on the EU-US Data Privacy Framework or the EU Standard Contractual Clauses.",
        ],
      },
      {
        heading: "3. Cookies",
        blocks: [
          "We only use technically necessary cookies and no cookies for advertising or analytics:",
          {
            list: [
              "Session cookie: keeps you signed in to your account. It is encrypted and deleted after 7 days at the latest or when you sign out.",
              "Language cookie: remembers whether you use the website in German or English.",
            ],
          },
          "No consent is required for these cookies, as they are necessary for the website to function.",
        ],
      },
      {
        heading: "4. Cookieless visitor statistics",
        blocks: [
          "To understand how our website is used, we keep our own cookieless statistics. These record the page visited, the referring website, campaign parameters (e.g. utm_source), device type, and the country and city that our hosting provider derives from the IP address.",
          "Your IP address is not stored. To count unique visits, we derive an encrypted value from your IP address and browser identifier that changes daily and cannot be used to identify you. Nothing is stored on your device.",
          "The legal basis is our legitimate interest in improving our service (Art. 6(1)(f) GDPR).",
        ],
      },
      {
        heading: "5. Applying as a member or business partner",
        blocks: [
          "When you apply to TheONE, we process the information from the application form, in particular:",
          {
            list: [
              "as a member: name, email address, phone number, date of birth, country and city, and the details you give about your interests, goals and other wishes",
              "as a business partner: company and brand name, sector, team size, address, website, names of the owner and contact person, email address, phone number, description of services and target clientele, and uploaded images",
            ],
          },
          "We use this data to review your application, contact you and, if approved, set up your account. The legal basis is the performance of pre-contractual measures (Art. 6(1)(b) GDPR).",
          "If an application is declined, we keep the email address and phone number only in encrypted (hashed) form, to recognise repeat applications.",
        ],
      },
      {
        heading: "6. Customer account",
        blocks: [
          "After approval you create an account with a username and password. The password is only stored in encrypted form. We process your account data to give you access to TheONE and the agreed services (Art. 6(1)(b) GDPR).",
        ],
      },
      {
        heading: "7. Database",
        blocks: [
          "Application and account data are stored in a database provided by MongoDB, Inc., 1633 Broadway, New York, NY 10019, USA. Images uploaded by business partners are stored with Vercel (Vercel Blob). Transfers to the USA are covered by the EU-US Data Privacy Framework or the EU Standard Contractual Clauses.",
        ],
      },
      {
        heading: "8. Email delivery",
        blocks: [
          "To send emails such as confirmations of receipt, approvals, activation links and notifications, we use the service Resend (Resend, Inc., USA). Your email address and the content of the message are processed for this purpose (Art. 6(1)(b) GDPR).",
        ],
      },
      {
        heading: "9. Payment processing",
        blocks: [
          "Payments for memberships and partnerships are processed by Stripe (Stripe Payments Europe, Ltd., 1 Grand Canal Street Lower, Dublin 2, Ireland). Stripe does not pass your payment details, such as card data, on to us; we only receive the information needed to match the payment. The legal basis is the performance of a contract (Art. 6(1)(b) GDPR). For more information, see Stripe's privacy policy.",
        ],
      },
      {
        heading: "10. TheONE POWER AI",
        blocks: [
          "When you use the AI assistant TheONE POWER AI, your messages are sent to and processed by Anthropic, PBC, 548 Market St, San Francisco, CA 94104, USA, in order to answer them. According to Anthropic, data sent through its API is not used to train AI models. The legal basis is the performance of a contract (Art. 6(1)(b) GDPR). Please do not enter particularly sensitive data in the chat that is not needed for your request.",
        ],
      },
      {
        heading: "11. TheONE SUPER APP",
        blocks: [
          "In the TheONE SUPER APP for iPhone we also process the following data. The app uses no advertising, no tracking and no third party analytics.",
          {
            list: [
              "Sign in: your account data (name, username, email address, phone number) and a sign in key that is stored only in encrypted form in your iPhone's keychain.",
              "Profile: city, country, interests, goals and what you tell TheONE POWER AI about yourself, so that its recommendations suit you.",
              "Conversations with TheONE POWER AI and spoken replies: your messages are sent to Anthropic to answer them (see section 10) and stored in your account. Your speech is turned into text by your iPhone's speech recognition only on the device itself; your voice never leaves your iPhone and is not sent to Apple or anyone else. Where your iPhone cannot do this for a language, only typing is available there. For spoken replies we send the text of the reply to ElevenLabs, Inc., USA; your voice is not sent.",
              "TheONE POWER AI's memory: what you tell TheONE POWER AI about yourself that will still matter later (for example your preferences, the names and birthdays of your family, allergies and diet, favourite places, goals) is kept by TheONE POWER AI as short notes in your account, at most 80, so it can support you personally in every conversation. Passwords, card and account numbers and codes are never kept. You can ask at any time what TheONE POWER AI knows about you, and have single notes or all of them deleted simply by saying so (for example \"Forget that\" or \"Forget everything\"). The notes are sent to Anthropic with every request (see section 10) and are deleted with your account.",
              "Contracts and documents for TheONE POWER AI: when you give TheONE POWER AI a contract, a letter or another document (scanned, as a PDF or from TheONE OFFICE), your iPhone reads the text on the device. The scan or the PDF itself stays on your iPhone. Only the text is sent to Anthropic for the review (see section 10) and stored with the conversation in your account, so you can ask about it later. It is deleted with your account. The review is general orientation, not legal advice for your case.",
              "Camera and photos (TheONE SKIN SCAN): your face photo is sent to Anthropic only for the analysis and is not stored by TheONE. Only the results (scores, care recommendations, notes) are stored. Photos for a before and after comparison stay on your iPhone if you wish.",
              "Body photos (TheONE BODY SCAN): your body photo is sent to Anthropic only for the reading and is not stored by TheONE. Only the results (scores, plan, notes) are stored, together with your weight and waist if you enter them. The photos for the before and after comparison stay encrypted on your iPhone and are deleted with your account.",
              "TheONE SOS: we store your emergency contacts (name and mobile number) and your health card (allergies, medication, conditions, blood type) in your account. When you send TheONE SOS, we pass your location, your message and, only if you switched it on, your health card to a TheONE partner clinic near you, and notify your emergency contacts who are TheONE members. Contacts without TheONE you text yourself from your iPhone. We keep a record of each use of TheONE SOS with place and recipients, so you and the clinic can see who was reached. The app always shows the local emergency number first, even without internet.",
              "Health and lifestyle data (TheONE LONGEVITY, TheONE AGE, TheONE SKIN SCAN, TheONE BODY SCAN): we store your answers and results in your account to show you your plan, your progress and suitable partners. These features give lifestyle guidance and do not replace medical advice, diagnosis or treatment.",
              "Blood values (TheONE LAB RESULTS): when you add a lab report in TheONE LONGEVITY (photo, scan or PDF), your iPhone reads the text on the device. The photo or PDF itself stays on your iPhone. Only the text is sent to Anthropic for the reading (see section 10). In your account we store only the values with unit and reference range, the day the blood was taken and the explanations, so you can see the trend over the years and TheONE POWER AI can advise you on it. We do not store names, date of birth, address, doctor or lab from the report. You can delete each report in the app; all reports are deleted with your account. The reading is guidance and does not replace a doctor's assessment.",
              "Prevention (TheONE PREVENTION): for your prevention plan we store your birth year, whether you are a woman or a man and the day you last had each check-up. The app adds reminders to your iPhone's Reminders only with your permission. The doctors and clinics in the plan are recommendations by TheONE; we do not send them any data. You book an appointment with them directly.",
              "Fitness plan (TheONE FITNESS): for your training plan we store your choices (goal, training days, place, duration, your notes) and the plan in your account. To fit it to you, TheONE POWER AI uses your age, weight and waist from TheONE BODY SCAN, the averages from TheONE HEALTH and blood values outside the reference range from TheONE LAB RESULTS; these are sent to Anthropic to create the plan (see section 10). The plan is a training suggestion and does not replace medical advice.",
              "TheONE HEALTH in TheONE LONGEVITY (your iPhone's Health app): only if you allow it in the app, TheONE reads your sleep, steps, resting heart rate, heart rate variability and VO2max from your iPhone's Health app. The individual measurements stay on your iPhone. Only averages of the last 7 and 30 days are sent to TheONE and stored in your account, so TheONE POWER AI can advise you with real values; for the reply in a conversation they are sent to Anthropic (see section 10). We never use data from the Health app for advertising and never pass it on to or sell it to third parties. You can end the access at any time in the Health app or your iPhone's settings; you delete the stored averages in TheONE LONGEVITY or with your account.",
              "TheONE MATCH: your MATCH profile (first name, year of birth, gender and the gender you are looking for, height, appearance, profession, city, hobbies, intention, your text, your wishes) and your photos. Photos are stored with Vercel (Vercel Blob). Other members who fit you see your first name, age, city, profession, your details, your text and your photos, never your surname or contact details. Your answers to suggestions are stored as well. MATCH is only for people aged 18 and over.",
              "Messages: messages to other members and to business partners are stored and shown to the recipient. If a message is written in another language, it is sent to Anthropic for translation.",
              "Requests to business partners: when you request an appointment or an offer through the app, the business partner concerned receives your name and your request so that they can reply to you.",
              "Reporting and blocking: when you report or block a member, we store this with the reason and your note. The TheONE team reviews reports within 24 hours.",
              "Location: only if you allow it, the app uses your approximate location for the weather. We send the coordinates, rounded to about one kilometre and without any link to your account, to the Norwegian Meteorological Institute (MET Norway) and do not store them. When you ask TheONE POWER AI about the weather in a city, we send only the name of the city, without any link to your account, to Open-Meteo (open-meteo.com) to find where it is.",
              "Contacts: only when you ask TheONE POWER AI to write an email to someone does the app look up their email address in the contacts on your iPhone. Your contacts are not sent to us.",
              "TheONE OFFICE: appointments and tasks that you or TheONE POWER AI add for you (title, time, place, notes, reminder, time zone) are stored with your account, so TheONE POWER AI can remind you and manage them. Only if you allow it does the app also write these entries to a calendar and a reminders list called \"TheONE\" on your iPhone. Your other calendars and reminders are not sent to us.",
              "Documents: receipts and letters you photograph or scan in the app become a PDF on your iPhone and stay stored there. They are not sent to us. When you attach a document to an email, you send it yourself from your mail app.",
            ],
          },
          "The legal basis is the performance of a contract (Art. 6(1)(b) GDPR). Where health data or details that may reveal your sexual orientation are processed (TheONE SKIN SCAN, TheONE BODY SCAN, TheONE SOS, TheONE LONGEVITY with TheONE LAB RESULTS, TheONE PREVENTION, TheONE HEALTH (your iPhone's Health app) and TheONE FITNESS, TheONE AGE, TheONE MATCH, TheONE POWER AI's memory), the legal basis is your explicit consent (Art. 9(2)(a) GDPR), which you give by starting the feature concerned or, for the memory, by telling it and may withdraw at any time with effect for the future. When you send TheONE SOS and cannot give consent, passing on your details protects your vital interests (Art. 9(2)(c) GDPR). For reporting and blocking it is our legitimate interest in keeping our members safe (Art. 6(1)(f) GDPR).",
          "Deleting your account: you can delete your account yourself in the app at any time (Profile, Delete account). This deletes your account and all data that belongs to it, including conversations, results, your MATCH profile with photos and your messages, and ends any running membership. Our payment provider keeps invoice data for as long as the law requires.",
        ],
      },
      {
        heading: "12. Christmas prize draw",
        blocks: [
          "For the Christmas prize draw we use the data from your application to run the draw and to notify winners by email. It is not passed to third parties for marketing.",
          { link: { path: "giveaway-terms", label: "Terms and conditions of the Christmas prize draw" } },
        ],
      },
      {
        heading: "13. Retention",
        blocks: [
          "We keep personal data only for as long as it is needed for the purpose concerned or as long as statutory retention obligations apply, for example tax obligations for invoice data. After that, the data is deleted.",
        ],
      },
      {
        heading: "14. Your rights",
        blocks: [
          "You have the right at any time to:",
          {
            list: [
              "access the data we hold about you (Art. 15 GDPR)",
              "have inaccurate data corrected (Art. 16 GDPR)",
              "have your data deleted (Art. 17 GDPR)",
              "restrict processing (Art. 18 GDPR)",
              "data portability (Art. 20 GDPR)",
              "object to processing based on legitimate interests (Art. 21 GDPR)",
            ],
          },
          `To exercise these rights, please contact ${COMPANY.email}.`,
          "You also have the right to lodge a complaint with a data protection supervisory authority; in Spain this is the Agencia Española de Protección de Datos (www.aepd.es).",
        ],
      },
      {
        heading: "15. Changes",
        blocks: [
          "We update this privacy policy when our service or the legal requirements change. The version published on this page applies.",
        ],
      },
    ],
    updated: UPDATED.en,
  },
};

/* ------------------------------------------------------------------------ */
/* Giveaway terms                                                            */
/* ------------------------------------------------------------------------ */

const giveawayTerms: Record<Locale, LegalDocument> = {
  de: {
    title: "Teilnahmebedingungen: TheONE Weihnachtsverlosung 2026",
    sections: [
      {
        heading: "1. Veranstalter",
        blocks: [
          `Veranstalter der Verlosung ist ${COMPANY.name}, ${COMPANY.street}, ${COMPANY.city}, Spanien, Umsatzsteueridentifikationsnummer (VAT-ID) ${COMPANY.taxId}, E-Mail: ${COMPANY.email} („TheONE“).`,
        ],
      },
      {
        heading: "2. Teilnahme",
        blocks: [
          "Die Teilnahme ist kostenlos und an keinen Kauf gebunden. Teilnehmen kann, wer sich über die Website theone-superapp.com bei TheONE bewirbt:",
          { list: ["als Unternehmen (Geschäftspartner) oder", "als Privatperson (Mitglied)."] },
          "Jede vollständige Bewerbung, die bis zum 12. Dezember 2026, 23:59 Uhr (MEZ) eingeht, nimmt automatisch und einmalig an der Verlosung teil. Mehrfache Bewerbungen derselben Person oder desselben Unternehmens erhöhen die Gewinnchance nicht.",
        ],
      },
      {
        heading: "3. Teilnahmeberechtigung",
        blocks: [
          "Teilnahmeberechtigt sind natürliche Personen ab 18 Jahren sowie Unternehmen, vertreten durch eine bevollmächtigte Person. Ausgeschlossen sind Mitarbeitende von TheONE sowie alle an der Durchführung der Verlosung beteiligten Personen. Bei falschen Angaben oder Manipulationsversuchen kann TheONE Teilnehmende ausschließen.",
        ],
      },
      {
        heading: "4. Gewinne",
        blocks: [
          "Verlost werden 12 kostenlose Aufnahmen bei TheONE, als Mitgliedschaft für Privatpersonen oder als Partnerschaft für Unternehmen. Die kostenlose Aufnahme wird ausschließlich im Rahmen der Weihnachtsverlosung 2026 vergeben. Sie gilt für 12 Monate ab Aktivierung. Die Mitgliedsbeiträge bzw. die Jahresgebühr der Partnerschaft entfallen für diesen Zeitraum.",
          "Nach Ablauf der 12 Monate endet die kostenlose Aufnahme automatisch, ohne dass eine Kündigung erforderlich ist. Es entstehen keine Kosten und keine automatische Verlängerung. Wer TheONE danach weiter nutzen möchte, kann jederzeit eine kostenpflichtige Mitgliedschaft bzw. Partnerschaft zu den dann gültigen Konditionen abschließen.",
          "Die Gewinne sind nicht übertragbar und können nicht in bar ausgezahlt werden.",
        ],
      },
      {
        heading: "5. Ziehung und Benachrichtigung",
        blocks: [
          "Die Gewinner werden am 15. Dezember 2026 unter allen teilnahmeberechtigten Bewerbungen nach dem Zufallsprinzip gezogen. Da jede Bewerbung einzeln geprüft wird, setzt der Gewinn voraus, dass die Bewerbung die Aufnahmekriterien von TheONE erfüllt. Andernfalls wird ein Ersatzgewinner gezogen.",
          "Die Gewinner werden per E-Mail an die bei der Bewerbung angegebene Adresse benachrichtigt. Bestätigt ein Gewinner den Gewinn nicht innerhalb von 14 Tagen, verfällt er, und TheONE kann einen Ersatzgewinner ziehen.",
        ],
      },
      {
        heading: "6. Datenschutz",
        blocks: [
          `Die bei der Bewerbung angegebenen Daten verwendet TheONE zur Prüfung der Bewerbung, zur Durchführung der Verlosung und zur Benachrichtigung der Gewinner. Eine Weitergabe an Dritte zu Werbezwecken erfolgt nicht. Anfragen richten Sie bitte an ${COMPANY.email}. Weitere Informationen, auch zu Ihren Rechten, finden Sie in unserer Datenschutzerklärung:`,
          { link: { path: "privacy", label: "Datenschutzerklärung" } },
        ],
      },
      {
        heading: "7. Vorzeitige Beendigung",
        blocks: [
          "TheONE behält sich vor, die Verlosung aus wichtigem Grund ganz oder teilweise abzubrechen oder zu ändern, insbesondere wenn eine ordnungsgemäße Durchführung aus technischen oder rechtlichen Gründen nicht möglich ist.",
        ],
      },
      {
        heading: "8. Haftung",
        blocks: [
          "TheONE haftet nur für Vorsatz und grobe Fahrlässigkeit sowie bei Verletzung von Leben, Körper oder Gesundheit. Die Haftung nach zwingenden gesetzlichen Vorschriften bleibt unberührt.",
        ],
      },
      {
        heading: "9. Schlussbestimmungen",
        blocks: [
          "Es gilt spanisches Recht. Sollte eine Bestimmung unwirksam sein, bleibt die Wirksamkeit der übrigen Bestimmungen unberührt.",
        ],
      },
      {
        heading: "10. Hinweis zu Apple",
        blocks: [
          "Apple Inc. ist kein Sponsor dieser Verlosung und in keiner Weise an ihr beteiligt. Apple steht nicht in Verbindung mit der Verlosung, unterstützt sie nicht und ist nicht für ihre Durchführung verantwortlich.",
        ],
      },
    ],
    updated: UPDATED.de,
  },
  en: {
    title: "Terms and Conditions: TheONE Christmas Prize Draw 2026",
    sections: [
      {
        heading: "1. Organiser",
        blocks: [
          `The prize draw is organised by ${COMPANY.name}, ${COMPANY.street}, ${COMPANY.city}, Spain, VAT-ID ${COMPANY.taxId}, email: ${COMPANY.email} ("TheONE").`,
        ],
      },
      {
        heading: "2. Participation",
        blocks: [
          "Participation is free of charge and requires no purchase. To take part, apply to TheONE via theone-superapp.com:",
          { list: ["as a business (business partner), or", "as a private individual (member)."] },
          "Every complete application received by 12 December 2026, 23:59 (CET) automatically enters the draw once. Multiple applications from the same person or business do not increase the chance of winning.",
        ],
      },
      {
        heading: "3. Eligibility",
        blocks: [
          "Open to individuals aged 18 or over and to businesses represented by an authorised person. Employees of TheONE and anyone involved in running the draw are excluded. TheONE may exclude participants who give false information or attempt manipulation.",
        ],
      },
      {
        heading: "4. Prizes",
        blocks: [
          "12 free admissions to TheONE are being given away, as a membership for private individuals or a partnership for businesses. The free admission is granted exclusively as part of the Christmas Prize Draw 2026. It is valid for 12 months from activation. Membership fees or the annual partnership fee are waived for this period.",
          "After 12 months the free admission ends automatically, with no need to cancel. There are no costs and no automatic renewal. Anyone who wishes to continue using TheONE can take out a paid membership or partnership at the terms valid at that time.",
          "Prizes are non-transferable and cannot be exchanged for cash.",
        ],
      },
      {
        heading: "5. Draw and notification",
        blocks: [
          "Winners are drawn at random on 15 December 2026 from all eligible applications. As every application is reviewed individually, a prize requires the application to meet TheONE's admission criteria. Otherwise a replacement winner is drawn.",
          "Winners are notified by email at the address given in their application. If a winner does not confirm within 14 days, the prize lapses and TheONE may draw a replacement winner.",
        ],
      },
      {
        heading: "6. Data protection",
        blocks: [
          `Application data is used to review the application, run the draw and notify winners. It is not passed to third parties for marketing. Please send any requests to ${COMPANY.email}. For details, including your rights, see our privacy policy:`,
          { link: { path: "privacy", label: "Privacy Policy" } },
        ],
      },
      {
        heading: "7. Early termination",
        blocks: [
          "TheONE may cancel or change the prize draw in whole or in part for good cause, in particular if it cannot be run properly for technical or legal reasons.",
        ],
      },
      {
        heading: "8. Liability",
        blocks: [
          "TheONE is liable only for intent and gross negligence and for injury to life, body or health. Mandatory statutory liability is unaffected.",
        ],
      },
      {
        heading: "9. Final provisions",
        blocks: [
          "Spanish law applies. If any provision is invalid, the remaining provisions remain in effect.",
        ],
      },
      {
        heading: "10. Note on Apple",
        blocks: [
          "Apple Inc. is not a sponsor of this prize draw and is not involved in it in any way. Apple is not affiliated with the prize draw, does not endorse it and is not responsible for running it.",
        ],
      },
    ],
    updated: UPDATED.en,
  },
};

export const LEGAL = { imprint, privacy, giveawayTerms };

export function legalDoc(kind: keyof typeof LEGAL, locale: string): LegalDocument {
  return LEGAL[kind][locale === "en" ? "en" : "de"];
}
