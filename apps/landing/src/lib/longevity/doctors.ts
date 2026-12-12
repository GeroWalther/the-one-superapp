/**
 * Longevity doctors and clinics TheONE recommends in Germany, Austria,
 * Switzerland and Dubai: researched from their own websites, shown as
 * "recommended by TheONE" until they become TheONE partners themselves.
 */
export type LongevityDoctor = {
  id: string;
  name: string;
  doctor: string | null;
  city: string;
  country: "DE" | "AT" | "CH" | "AE";
  focus: string;
  services: string[];
  website: string;
};

// Checked on each website on 2026-12-12.
export const LONGEVITY_DOCTORS: LongevityDoctor[] = [
  {
    "id": "lanserhof-tegernsee",
    "name": "Lanserhof Tegernsee",
    "doctor": null,
    "city": "Tegernsee",
    "country": "DE",
    "focus": "Medical resort with longevity medicine, health checks and high-tech diagnostics",
    "services": [
      "checkup",
      "bloodwork",
      "longevity"
    ],
    "website": "https://lanserhof.com/en/lanserhof-tegernsee/"
  },
  {
    "id": "lanserhof-sylt",
    "name": "Lanserhof Sylt",
    "doctor": "Dr. med. Jan Stritzke",
    "city": "List (Sylt)",
    "country": "DE",
    "focus": "Longevity Check retreat, health checks, precision diagnostics",
    "services": [
      "checkup",
      "bloodwork",
      "longevity"
    ],
    "website": "https://lanserhof.com/en/lanserhof-sylt/"
  },
  {
    "id": "years",
    "name": "YEARS",
    "doctor": null,
    "city": "Berlin",
    "country": "DE",
    "focus": "Physician-led one-day longevity check-ups, 100+ biomarkers, whole-body MRI",
    "services": [
      "checkup",
      "bloodwork",
      "cardio",
      "skin",
      "longevity",
      "executive"
    ],
    "website": "https://www.years.co/en"
  },
  {
    "id": "helios-prevention-center-muenchen",
    "name": "Helios Prevention Center München",
    "doctor": "Dr. med. David Stobbe",
    "city": "München",
    "country": "DE",
    "focus": "One-day preventive check-up for individuals and executives",
    "services": [
      "checkup",
      "bloodwork",
      "cardio",
      "skin",
      "executive"
    ],
    "website": "https://www.helios-gesundheit.de/standorte-angebote/praevention/standorte/hpc-muenchen/"
  },
  {
    "id": "praeventive-sportmedizin-und-sportkardiologie-der-tum",
    "name": "Präventive Sportmedizin und Sportkardiologie der TUM",
    "doctor": null,
    "city": "München",
    "country": "DE",
    "focus": "University preventive medicine and sports cardiology check-ups",
    "services": [
      "checkup",
      "bloodwork",
      "cardio"
    ],
    "website": "https://www.sport.mri.tum.de/en"
  },
  {
    "id": "metamedicum",
    "name": "Metamedicum",
    "doctor": "Prof. Dr. Baumgart",
    "city": "Düsseldorf",
    "country": "DE",
    "focus": "Private specialist centre for cardio, gastro and whole-body check-ups",
    "services": [
      "checkup",
      "cardio",
      "colon"
    ],
    "website": "https://metamedicum.de"
  },
  {
    "id": "medizinicum-hamburg",
    "name": "MEDIZINICUM Hamburg",
    "doctor": null,
    "city": "Hamburg",
    "country": "DE",
    "focus": "Centre for health check-ups and preventive medicine, cancer screening",
    "services": [
      "checkup",
      "cardio",
      "colon"
    ],
    "website": "https://www.medizinicum.de"
  },
  {
    "id": "max-grundig-klinik",
    "name": "Max Grundig Klinik",
    "doctor": null,
    "city": "Bühl",
    "country": "DE",
    "focus": "Private clinic prevention centre with check-up programs",
    "services": [
      "checkup",
      "women",
      "men",
      "executive"
    ],
    "website": "https://www.max-grundig-klinik.de"
  },
  {
    "id": "praeventive-medizin-universitaetsmedizin-mainz",
    "name": "Präventive Medizin, Universitätsmedizin Mainz",
    "doctor": null,
    "city": "Mainz",
    "country": "DE",
    "focus": "University preventive check-ups for private and self-pay patients",
    "services": [
      "checkup",
      "cardio"
    ],
    "website": "https://www.unimedizin-mainz.de/praeventive-medizin/en/preventive-medicine.html"
  },
  {
    "id": "lanserhof-lans",
    "name": "Lanserhof Lans",
    "doctor": "Dr. Katharina Sandtner",
    "city": "Lans (Innsbruck)",
    "country": "AT",
    "focus": "Original Lanserhof medical resort: health checks, longevity medicine",
    "services": [
      "checkup",
      "bloodwork",
      "longevity"
    ],
    "website": "https://lanserhof.com/en/lanserhof-lans/"
  },
  {
    "id": "vivamayr-maria-woerth",
    "name": "VIVAMAYR Maria Wörth",
    "doctor": null,
    "city": "Maria Wörth",
    "country": "AT",
    "focus": "Medical health resort: diagnostics, health check, healthy ageing and longevity",
    "services": [
      "checkup",
      "longevity"
    ],
    "website": "https://www.vivamayr.com"
  },
  {
    "id": "mayrlife-medical-health-resort-altaussee",
    "name": "MAYRLIFE Medical Health Resort Altaussee",
    "doctor": "Dr. med. univ. Melanie Gatt",
    "city": "Altaussee",
    "country": "AT",
    "focus": "Medical health resort with leader performance and longevity programs",
    "services": [
      "checkup",
      "longevity",
      "executive"
    ],
    "website": "https://www.mayrlife.com"
  },
  {
    "id": "park-igls-medical-spa-resort",
    "name": "Park Igls Medical Spa Resort",
    "doctor": "Dr. Peter Gartner",
    "city": "Innsbruck",
    "country": "AT",
    "focus": "Medical resort with one-week preventive medical check",
    "services": [
      "checkup",
      "cardio"
    ],
    "website": "https://www.park-igls.at"
  },
  {
    "id": "wiener-privatklinik",
    "name": "Wiener Privatklinik",
    "doctor": "Dr. David Weidenauer",
    "city": "Wien",
    "country": "AT",
    "focus": "Private hospital check-ups incl. Deluxe Woman and Man packages",
    "services": [
      "checkup",
      "bloodwork",
      "cardio",
      "colon",
      "skin",
      "women",
      "men"
    ],
    "website": "https://wiener-privatklinik.com/en/"
  },
  {
    "id": "prescan",
    "name": "Prescan",
    "doctor": null,
    "city": "Wien",
    "country": "AT",
    "focus": "Total Body Scan prevention diagnostics (MRI, CT, lab, cardio)",
    "services": [
      "checkup",
      "bloodwork",
      "cardio",
      "skin",
      "colon"
    ],
    "website": "https://www.prescan.at"
  },
  {
    "id": "clinique-la-prairie",
    "name": "Clinique La Prairie",
    "doctor": null,
    "city": "Montreux",
    "country": "CH",
    "focus": "Longevity medicine pioneer: revitalisation programs, health diagnostic",
    "services": [
      "checkup",
      "longevity"
    ],
    "website": "https://www.cliniquelaprairie.com"
  },
  {
    "id": "chenot-palace-weggis",
    "name": "Chenot Palace Weggis",
    "doctor": null,
    "city": "Weggis",
    "country": "CH",
    "focus": "Medical diagnostics, prevention and ageing-well programs",
    "services": [
      "checkup",
      "longevity"
    ],
    "website": "https://www.chenot.com"
  },
  {
    "id": "check-up-center-hirslanden",
    "name": "Check-up Center Hirslanden",
    "doctor": null,
    "city": "Zürich",
    "country": "CH",
    "focus": "Executive and Platinum check-ups incl. MRI, cardio and colonoscopy",
    "services": [
      "checkup",
      "bloodwork",
      "cardio",
      "skin",
      "colon",
      "executive"
    ],
    "website": "https://www.hirslanden.ch/en/klinik-hirslanden/centers/check-up-center-hirslanden-zurich/check-ups.html"
  },
  {
    "id": "universitaetsspital-zuerich-medical-checkup",
    "name": "Universitätsspital Zürich, Medical Checkup",
    "doctor": null,
    "city": "Zürich",
    "country": "CH",
    "focus": "University hospital preventive check-up, also for executives",
    "services": [
      "checkup",
      "bloodwork",
      "cardio",
      "executive"
    ],
    "website": "https://www.usz.ch"
  },
  {
    "id": "tamina-health-grand-resort-bad-ragaz",
    "name": "Tamina Health, Grand Resort Bad Ragaz",
    "doctor": "Dr. med. Alexandra Dopplinger",
    "city": "Bad Ragaz",
    "country": "CH",
    "focus": "Longevity and prevention centre: health check-up, VO2max, DXA, lab",
    "services": [
      "checkup",
      "bloodwork",
      "longevity"
    ],
    "website": "https://www.grandresort.ch/en/tamina-health/programs/longevity"
  },
  {
    "id": "longevity-center-switzerland",
    "name": "Longevity Center Switzerland",
    "doctor": "Dr. Christine Pfeiffer, MD, PhD",
    "city": "Zürich",
    "country": "CH",
    "focus": "Individualized longevity check-ups and personal longevity plans",
    "services": [
      "checkup",
      "longevity"
    ],
    "website": "https://longevity-center.eu/longevity-center-switzerland"
  },
  {
    "id": "longevity-hub-by-clinique-la-prairie",
    "name": "Longevity Hub by Clinique La Prairie",
    "doctor": null,
    "city": "Dubai",
    "country": "AE",
    "focus": "Longevity Index biomarker assessment and physician-led programs",
    "services": [
      "checkup",
      "longevity"
    ],
    "website": "https://longevity-hub.cliniquelaprairie.com/dubai/"
  },
  {
    "id": "king-s-college-hospital-london-in-dubai-longevity-clinic",
    "name": "King's College Hospital London in Dubai, Longevity Clinic",
    "doctor": null,
    "city": "Dubai",
    "country": "AE",
    "focus": "Biological age testing, biomarker and genetic risk based longevity plans",
    "services": [
      "checkup",
      "bloodwork",
      "longevity",
      "executive"
    ],
    "website": "https://kingscollegehospitaldubai.com/service/longevity-clinic/"
  },
  {
    "id": "omics-precision-health",
    "name": "OMICS Precision Health",
    "doctor": "Dr. Mishkat Shehata",
    "city": "Dubai",
    "country": "AE",
    "focus": "Physician-led healthspan medicine, full-body diagnostics, biomarkers",
    "services": [
      "checkup",
      "bloodwork",
      "longevity",
      "executive"
    ],
    "website": "https://www.omicsprecisionhealth.com"
  },
  {
    "id": "longevium",
    "name": "Longevium",
    "doctor": "Dr. Ksenia Butova",
    "city": "Dubai",
    "country": "AE",
    "focus": "Longevity and metabolic health clinic, Longevity Day biomarker assessment",
    "services": [
      "checkup",
      "bloodwork",
      "longevity",
      "men",
      "women"
    ],
    "website": "https://longevium.clinic"
  },
  {
    "id": "mediclinic-city-hospital",
    "name": "Mediclinic City Hospital",
    "doctor": null,
    "city": "Dubai",
    "country": "AE",
    "focus": "Hospital Executive Plus preventive health package",
    "services": [
      "checkup",
      "bloodwork",
      "cardio",
      "men",
      "women",
      "executive"
    ],
    "website": "https://www.mediclinic.ae/en/services/preventive-care"
  },
  {
    "id": "fakeeh-university-hospital",
    "name": "Fakeeh University Hospital",
    "doctor": null,
    "city": "Dubai",
    "country": "AE",
    "focus": "University hospital executive health check with lab, imaging, DXA",
    "services": [
      "checkup",
      "bloodwork",
      "cardio",
      "men",
      "executive"
    ],
    "website": "https://fuh.care"
  },
  {
    "id": "endocare-clinic",
    "name": "Endocare Clinic",
    "doctor": "Dr. Hecham Harb",
    "city": "Dubai",
    "country": "AE",
    "focus": "Endocrinologist-led metabolic health, biomarker check-ups, longevity plans",
    "services": [
      "checkup",
      "bloodwork",
      "longevity"
    ],
    "website": "https://endocare-clinic.com"
  }
];
