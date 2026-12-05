# SISPAA `cpTyp` (complaint type) semantics & routing — CR notes

Scope: the public complaint form at `https://pcb.spab.gov.my/eApps/sdmscasepool/SdmsCasePool/add.do`
(the national BPA/SPAB portal). Written 2026-12-05 from live probing of the form + official
guides. Every claim below is labelled **[observed]** (reproduced live or read in the form HTML),
**[doc]** (stated in an official guide/page), or **[inference]** (read across sources — not
confirmed). Unknowns are marked **UNKNOWN**. Nothing here is fabricated.

---

## 1. The `cpTyp` field

National portal options (verbatim from the rendered form) **[observed]**:

| Label | `cpTyp` value |
|---|---|
| Cadangan (suggestion) | `22` |
| Complaint | `15` |
| Penghargaan (praise) | `23` |
| Pertanyaan (inquiry) | `21` |
| Private Sector Complaint | `2021` |

A SISPAA instance deployed for a specific agency can carry a different (richer) list.
Example — the SISPAA-PBT instance for Majlis Bandaraya Shah Alam
(`https://mbsa.spab.gov.my/eApps/sdmscasepool/SdmsCasePool/add.do`) offers **[observed]**:
`Aduan` (15), `Aduan Berulang` (3783), `Cadangan` (22), `Penghargaan` (23), `Permohonan` (3701),
`Pertanyaan` (21) — and **no** `Private Sector Complaint`. Codes 15/22/23/21 are shared across
instances, so the type taxonomy is global and instance-specific types are additions, not
renames **[inference from observed codes]**.

## 2. Does `cpTyp` change target-agency routing? — No, not client-side

Evidence **[observed]**, reproduced live on 2026-12-05:

1. The form render is **identical** for all five values of `add.do?cpTyp=…` (15, 21, 22, 23, 2021):
   same markup, same `cpTyp` options, same `cpTarget1` root `<option value="44261:N">Goverment of
   Malaysia</option>`. Only per-request noise differs (timestamps, Struts token, `jsessionid`).
2. The `cpTyp` `<select>` has **no `onchange` handler** — no client-side code branches the target
   UI on type.
3. The AJAX that loads target levels
   (`POST /eApps/sdmscasepool/SdmsCasePool/loadTargetList.do`, body
   `parentId=<id>&dbComn=N&level=<n>`) accepts **no type parameter**, and returns the same
   children for a given `parentId` regardless of the session's `cpTyp` (verified with a
   `cpTyp=23` session).
4. Target selection is mandatory for every type (`cpSubject`, `cpDetail`, `cpTyp`, `rqName` and
   the `cpTarget` cascade are validated the same way).

**Conclusion: on the public form, type and target are fully decoupled — any `cpTyp` can be
addressed to any node of the agency tree.** Routing differences happen *after* submission,
inside BPA's case management (see §3), not in the form.

One caveat to keep straight: this covers the *rendered form and the tree endpoint*. Whether
`save.do` rejects a specific type/target combination server-side is **UNKNOWN** (not tested —
submitting live test complaints to a government portal was out of scope).

## 3. What each type does downstream (officer-side workflow)

Source: *Panduan Pengguna SISPAA: Penyiasat* (investigator's guide), an official guide shipped
with SISPAA instances (read at `https://moh.spab.gov.my/eApps/web/help/investigator.pdf`) **[doc]**:

- Officers classify every incoming item (`Maklum Balas`) as **Aduan** (complaint) or
  **Bukan Aduan** (not-a-complaint). Aduan is then split into *1st Level* / *2nd Level*
  ("cara penyelesaian adalah berbeza" — resolution differs; the guide does not spell out the
  operational difference in this chapter → **UNKNOWN** beyond "different").
- **Bukan Aduan** sub-types: *Cadangan, Dasar/Politik, Penghargaan, Personal, Carian,
  Private Company*. The guide states: *"Bukan Aduan akan disiasat oleh BPA"* — non-complaints
  are handled/investigated **by BPA itself** rather than worked as an agency investigation.
- **Swasta** — *"aduan yang ditujukan untuk pihak swasta"* (complaints directed at private
  parties): *"aduan swasta akan disiasat oleh bpa"* — **private-sector complaints are
  investigated by BPA**. This is the best available answer for how `Private Sector Complaint`
  (2021) routes differently: it is treated as complaints *against private parties* and stays
  with BPA, unlike Complaints against agencies which land on the target agency. Mapping public
  `2021` → officer "Swasta" is **[inference]** (same wording "swasta"/"private sector", but the
  guides never show the public field).
- The officer's *Jabatan* (department) field records *"Jabatan yang diadu oleh Pelanggan"* — the
  department the citizen complained about — and its picker branches into
  **"Jabatan Persekutuan, Kerajaan Negeri atau Swasta"** (federal, state, private). Officers
  may select **more than one** department.
- Case statuses in the public guide (`https://atm.spab.gov.my/eApps/web/help/public.pdf`):
  Draf/awaiting verification, Ditolak (rejected), **Forward — "Aduan telah dipanjangkan ke
  Agensi lain kerana bukan di bawah bidang kuasa Agensi"** (forwarded to another agency when it
  is outside the receiving agency's jurisdiction), in investigation, Selesai, Tutup. So a
  mis-targeted case is *forwarded*, not dropped **[doc]**.

Cross-check on scope: the official MyGovernment SISPAA page
(`https://www.malaysia.gov.my/feedback/integrated-complaint-management-system-sispaa`, BM + EN)
lists what public complaints may be about (delay/no action, unfair action, lack of public
facilities, policy/law weaknesses, abuse of power, misconduct, failure of procedure, poor
service quality, failure of enforcement, various) and what is **not** in BPA's jurisdiction:
PAC matters, MACC cases, Legal Aid matters, settled government policy, family/personal
problems, and *"Tuntutan Berbentuk 'Civil' antara individu/syarikat"* (civil claims between
individuals/companies) **[doc]**. Read together with the investigator guide: a private-company
*service/compliance grievance* can be logged and handled by BPA, but a pure civil claim between
parties is rejected. Where exactly SISPAA draws that line is **UNKNOWN**.

## 4. Penghargaan / Cadangan: federal only, or local/state?

**Answer: not federal-only.** The full agency tree — federal *and* state/local — is offered
identically for every `cpTyp` (§2), and the tree includes state and local-authority nodes
(see `testdata/target_tree.json`). Furthermore, local authorities run their **own** SISPAA
instances under the same platform: *SISPAA-PBT — "Sistem Pengurusan Aduan Awam Pihak Berkuasa
Tempatan … dibangunkan oleh Biro Pengaduan Awam (BPA) sebagai sistem aduan kepada Pihak Berkuasa
Tempatan"* (seen at `https://mbsa.spab.gov.my/`) **[observed/doc]**, and their public pages
explicitly invite aduan/cadangan/penghargaan/pertanyaan about municipal services — e.g. Majlis
Daerah Raub lists *"kerosakan kemudahan awam (lampu jalan, jalan berlubang, longkang tumpat) …
masalah kebersihan"* (`https://mdraub.gov.my/ms/rakyat/e-perkhidmatan/sispa`) **[doc]**.

So a Penghargaan or Cadangan about a local service can be directed at the local/municipal
agency. Whether BPA *forwards* praise/suggestions to that agency or answers them centrally
("Bukan Aduan akan disiasat oleh BPA") is **UNKNOWN** — the citizen-visible effect is the same:
you pick the local agency as the target.

## 5. `Private Sector Complaint` routing

- Only present on the national portal (`2021`), absent on the PBT instance **[observed]**.
- Best documented behaviour: treated as *"aduan yang ditujukan untuk pihak swasta … akan
  disiasat oleh BPA"* — investigated by BPA itself rather than routed to a government target
  agency **[doc]** (investigator guide; mapping to public code 2021 is **[inference]**).
- The target cascade is still shown and mandatory in the form for 2021 like every other type
  **[observed]** — what the server does with that target for a private-sector complaint is
  **UNKNOWN**.
- Tension to note: MyGovernment lists civil claims between individuals/companies as
  out-of-jurisdiction **[doc]** (see §3).

## 6. Recommendations for the 9 municipal grievance subjects

All nine are service-delivery grievances → **`cpTyp` = Complaint (`15`)** in every case. None of
them is a suggestion, praise, or inquiry; using Cadangan/Penghargaan/Pertanyaan would route them
into BPA's "Bukan Aduan" handling, which is not what a citizen wants for a broken streetlight.
Routing column = which target to pick: **LOCAL** = the PBT/municipal (or city hall) serving the
citizen's location, picked in the tree under `State Goverment` → the state → the PBT, or by using
the PBT's own SISPAA-PBT portal directly; **FEDERAL** = a federal ministry/agency.

| # | Subject | cpTyp | Route | Notes |
|---|---|---|---|---|
| 1 | Flooding / banjir | Complaint (15) | **LOCAL** (PBT/state drainage); federal for major rivers/flash floods | Local drains are PBT; large drainage/rivers sit with federal JPS and disaster coordination with NADMA. Mis-targeting is forwarded (status `Forward`), so local-first is safe. |
| 2 | Illegal parking | Complaint (15) | **LOCAL** (PBT) | PBT enforces parking/municipal by-laws; police (PDRM, federal) handle traffic compounds on roads under their enforcement. Start with the PBT. |
| 3 | Fallen tree / branch | Complaint (15) | **LOCAL** (PBT) | PBT maintains roadside trees/parks. |
| 4 | Pothole / road damage | Complaint (15) | **LOCAL** (PBT) for municipal roads; **FEDERAL** (JKR) for federal roads | Road ownership decides the target: municipal road → PBT; federal road → Jabatan Kerja Raya. State roads → state JKR. |
| 5 | Garbage / waste not collected | Complaint (15) | **LOCAL** (PBT) | Collection is arranged by the PBT (directly or via concessionaire); this is the archetypal SISPAA-PBT case. |
| 6 | Streetlight out | Complaint (15) | **LOCAL** (PBT) | PBT maintains street lighting; in Sabah/Sarawak the supply utility may be the operative party **[inference — confirm per state]**. |
| 7 | Blocked / clogged drain | Complaint (15) | **LOCAL** (PBT) | Drain maintenance/clearing is a PBT duty. |
| 8 | Illegal dumping | Complaint (15) | **LOCAL** (PBT) first; federal DOE (Jabatan Alam Sekitar) for environmental-quality offences | PBT enforces local by-laws/nuisance; persistent or hazardous dumping is also a federal environmental enforcement matter. |
| 9 | Noise / nuisance | Complaint (15) | **LOCAL** (PBT) for by-law matters (construction, premises licensing); **FEDERAL** (PDRM) for public-order noise | Pick PBT for licensed-premises/construction nuisance; police for night-time public order noise. |

Practical note that follows from §3: BPA's own answer to "wrong agency" is `Forward` — the case
moves to the agency with jurisdiction. That makes **local-first** the dominant strategy for
municipal subjects: the local agency is the one with jurisdiction over 2–8 by default, and a
mis-pick degrades into a forward, not a rejection.

## 7. Sources

Form / endpoints (observed live 2026-12-05):
- `https://pcb.spab.gov.my/eApps/sdmscasepool/SdmsCasePool/add.do` (render; also probed with
  `?cpTyp=15|21|22|23|2021`)
- `https://pcb.spab.gov.my/eApps/sdmscasepool/SdmsCasePool/loadTargetList.do` (target tree AJAX)
- `https://pcb.spab.gov.my/eApps/system/index.do` (portal shell; FAQ link is "under construction")
- `https://mbsa.spab.gov.my/eApps/sdmscasepool/SdmsCasePool/add.do` (SISPAA-PBT instance render)
- `https://mbsa.spab.gov.my/` (SISPAA-PBT description)
- Captured reference: `server/internal/sispaa/testdata/render_a.html`

Official guides / pages:
- `https://moh.spab.gov.my/eApps/web/help/investigator.pdf` — Panduan Pengguna SISPAA: Penyiasat
  (officer guide; type taxonomy, "Bukan Aduan … disiasat oleh BPA", "aduan swasta akan disiasat
  oleh bpa", org picker "Jabatan Persekutuan, Kerajaan Negeri atau Swasta", multi-Jabatan)
- `https://atm.spab.gov.my/eApps/web/help/public.pdf` (identical copy at
  `https://pcb.spab.gov.my/eApps/web/help/public.pdf`) — Panduan Pengguna SPAB: Orang Awam
  (status list incl. `Forward` definition)
- `https://www.mbpj.gov.my/sites/default/files/manual_panduan_sispaa_orang_awam.pdf` — MBPJ copy
  of the public user guide (form walkthrough)
- `https://jpn.spab.gov.my/eApps/web/help/report.pdf` — officer reporting guide (Jenis Maklum
  Balas statistics)
- `https://www.malaysia.gov.my/feedback/integrated-complaint-management-system-sispaa` (BM) and
  `https://www.malaysia.gov.my/en/feedback/integrated-complaint-management-system-sispaa` (EN) —
  scope of public complaints; out-of-jurisdiction list
- `https://mdraub.gov.my/ms/rakyat/e-perkhidmatan/sispa` — PBT SISPAA page (municipal issue
  categories: streetlights, potholes, drains, cleanliness)
- `https://mediadigitaljohor.gov.my/myaduan-johor-perkukuh-pengurusan-aduan-rakyat` — Johor
  complaint categories (roads, streetlights, waste, drainage, trees)
- `https://prpmv1.dbp.gov.my/Search.aspx?k=cadangan&d=19` — corroborates the four maklum balas
  kinds "aduan, cadangan, pertanyaan dan penghargaan" being channelled via SISPAA (weak source,
  search snippet only)

Search budget: 5 web searches used (cap respected).
