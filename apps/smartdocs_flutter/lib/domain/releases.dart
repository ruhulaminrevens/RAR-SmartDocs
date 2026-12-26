/// Release history shown in the one-time "What's new" popup after updates
/// and under Settings → App. Keep [currentAppVersion] in sync with the top
/// entry of [releaseNotes].
library;

class ReleaseNote {
  const ReleaseNote({
    required this.version,
    required this.date,
    required this.highlights,
  });

  final String version;
  final String date;
  final List<String> highlights;
}

const currentAppVersion = '0.4.16';

const releaseNotes = <ReleaseNote>[
  ReleaseNote(
    version: '0.4.16',
    date: '2026-12-26',
    highlights: [
      'Assistant: the ✨ button at the bottom right answers questions about the open vault, in Bangla or English, such as "passport কোথায়?", "কোনটার মেয়াদ শেষ হচ্ছে?" or "Review-এ কয়টা?".',
      'It finds a document by its name, category or read text, says where it is filed and when it expires, and opens it with one tap. A follow-up such as "এটার মেয়াদ কবে?" means the document just shown.',
      'Everything is worked out on this device. Nothing of your documents or questions is sent anywhere, and the chat is gone when the window closes.',
    ],
  ),
  ReleaseNote(
    version: '0.4.15',
    date: '2026-12-22',
    highlights: [
      'Personal is now the head of all your companies: open Personal to see every company\'s files together in the Vault, Command center, Review queue and search, each marked with the company it belongs to.',
      'Command center → Personal & companies: how many files each one holds, waits for review or needs renewal. Tap one to see only its files.',
      'Switch company from the top bar: tap the name to see every company and open one, and you stay on the page you were on.',
      'Move now has two tabs, Category and Company, in the Vault and in the Review queue, so files can go to another company in one step.',
      'The account menu is short: your profile, members, settings and sign out.',
      'Settings → Account: a profile photo, and every company with its own logo. Pictures stay on this device.',
    ],
  ),
  ReleaseNote(
    version: '0.4.14',
    date: '2026-12-22',
    highlights: [
      'OneDrive: copies are checked with the checksum OneDrive itself reports, so files no longer fail after they arrive.',
      'OneDrive stays connected for up to a day: when the one-hour access ends, the app renews it without a pop-up.',
      'A OneDrive failure now says why, in the notice and on the document.',
      'On a computer, notices appear at the top right instead of over the page.',
    ],
  ),
  ReleaseNote(
    version: '0.4.13',
    date: '2026-12-22',
    highlights: [
      'Command center: new Needs attention (review, expired, expiring, upload pending or failed), By document type and Recent activity panels; every row and number card opens the right place.',
      'Settings: an account card (sign-in, open vault, Drive, version) and a clearer menu with a short note under each section.',
    ],
  ),
  ReleaseNote(
    version: '0.4.12',
    date: '2026-12-22',
    highlights: [
      'A paper that names one of your business vaults (for example a sister company) is filed in that vault, even when another business vault is open.',
      'Move to vault: send one or many filed documents, with their history and Drive copies, to another vault from the Vault\'s More menu or the selection bar.',
      'Google Drive buttons sit on one line, and "Stay linked" shows only when the server has confirmed there is no lasting link.',
      'Live intake shows each filed document\'s new name instead of the scanner\'s file name.',
    ],
  ),
  ReleaseNote(
    version: '0.4.11',
    date: '2026-12-22',
    highlights: [
      'Google Drive no longer drops overnight or asks for "Stay linked" again: the lasting link is fetched again once sign-in comes back after the app opens, and it carries over when you switch vaults.',
    ],
  ),
  ReleaseNote(
    version: '0.4.10',
    date: '2026-12-22',
    highlights: [
      'Files go to Google Drive right after you approve or edit them: lapsed access is renewed first, and anything that missed its turn is tried again within a minute instead of waiting for Sync.',
      'Clear Drive status: "Uploading…" while a file is going up, "Upload pending" while it waits in line, "Verified" once Drive has a matching copy.',
      'Mouse-wheel scrolling on Sources & storage, Team and Settings no longer springs back: the wheel was being smoothed twice.',
    ],
  ),
  ReleaseNote(
    version: '0.4.9',
    date: '2026-12-22',
    highlights: [
      'On a phone the "Update ready" bar is one slim line (icon, version, Update, close) instead of a tall box over the page.',
    ],
  ),
  ReleaseNote(
    version: '0.4.8',
    date: '2026-12-22',
    highlights: [
      'Rename is easy to find: tap the file name under "Files to" in the Review queue, or the pencil beside the name in the Vault. In Edit the File name box comes first and shows the extension that stays.',
      'The preview had two buttons that did the same thing; one is left (the arrows at the top right).',
    ],
  ),
  ReleaseNote(
    version: '0.4.7',
    date: '2026-12-22',
    highlights: [
      'Fix page in Edit: drag four corners onto a tilted photo of a paper (found for you when the paper stands out), turn it, clean it, and save it upright on an A4 PDF page or as a JPG, from the photo\'s full resolution. The photo as it came stays in Trash for 30 days.',
      'Rename in Edit: type a name of your own (blank goes back to the automatic name); the Drive copy is renamed too. Works for waiting and already approved files.',
      'Text in Edit and Preview: the words of a photo or PDF lie over it, so you can select them with a finger or the mouse and Copy.',
    ],
  ),
  ReleaseNote(
    version: '0.4.6',
    date: '2026-12-22',
    highlights: [
      'Buttons across the app now use short English labels of one or two words (Add files, Select all, Move, Retry, Send link, Stay linked), so rows stay compact.',
      'Lines that spilled one or two words onto a new line are shorter: review status chips sit on one line, the "Files to" path stays on one line, and Add files, Folder and Camera share one row on Home.',
    ],
  ),
  ReleaseNote(
    version: '0.4.5',
    date: '2026-12-22',
    highlights: [
      'A filed document can still be corrected: open it in the Vault and press Edit to change its category, year or expiry. Its name, folder and Google Drive copy follow.',
      'Vault: the bar for ticked files is tidier, with Move to… and Trash side by side.',
    ],
  ),
  ReleaseNote(
    version: '0.4.4',
    date: '2026-12-22',
    highlights: [
      'Light mode is easier to read: buttons that are waiting (for example while files are being read) now show a soft tinted look with clear words instead of a dull grey block.',
      'Review queue: Approve, Edit and Reject sit on one line, also on a phone. The "pick several files" bar is tidier, with Move to… beside the select button.',
      'Vault: Preview, Move and Download share one compact row; Open in Drive, Reminder, Keep OCR local and Remove live under the … button.',
      'Sources & storage: storage choices are a neat two-column grid, Sync now and Disconnect share one line, and on a phone the controls use the full width.',
    ],
  ),
  ReleaseNote(
    version: '0.4.3',
    date: '2026-12-22',
    highlights: [
      'Uploads keep going: while files are read or copied to Drive the screen stays on, and switching to another app no longer slows the batch to a crawl.',
      'If the phone still pauses the app (locked for long, battery saver), the vault is saved after every file and unfinished Drive copies go on by themselves when you come back, without a tap.',
    ],
  ),
  ReleaseNote(
    version: '0.4.2',
    date: '2026-12-21',
    highlights: [
      'Unwanted files go in one step: tick several in the Review queue and Reject them together (they leave the list at once), or tick several in the Vault and send them to Trash together.',
      'Trash can be emptied in one go, and Delete forever can also send the Google Drive copy to Drive\'s own trash (restorable there for 30 days).',
    ],
  ),
  ReleaseNote(
    version: '0.4.1',
    date: '2026-12-21',
    highlights: [
      'Review queue preview fits the screen: one PDF page at a time with arrows, a page counter and small pages to jump between, instead of a long scroll.',
      'If Google Drive is on the hour-long connection, a "keep it connected" button links it once so it stays connected for days; the Drive text now shows which one is in use.',
      'New LC & Import Docs category: bills of exchange, commercial invoices, packing lists, bills of lading and L/C papers no longer land in TIN or BIN.',
    ],
  ),
  ReleaseNote(
    version: '0.4.0',
    date: '2026-12-21',
    highlights: [
      'Google Drive stays connected for days when you are signed in: connect once, and the app fetches fresh access by itself. Disconnect removes the link everywhere.',
      'The Review queue now shows the real pages of a PDF instead of the text read from it, and vault cards show each PDF\'s first page. Tap a page for the full viewer.',
      'When a file cannot reach Google Drive, its details now say why in plain words and offer one tap to send it again. If Google\'s access ran out mid-way, the app renews it and retries by itself.',
    ],
  ),
  ReleaseNote(
    version: '0.3.10',
    date: '2026-12-21',
    highlights: [
      'Cloud connections survive a reload or an app update: Google Drive and OneDrive stay connected until Google or Microsoft ends the session (about an hour), and WebDAV and Dropbox until you press Disconnect, which also removes the saved login from this device.',
      'More breathing room in the Choose documents filters: search, chips and select buttons no longer touch.',
    ],
  ),
  ReleaseNote(
    version: '0.3.9',
    date: '2026-12-21',
    highlights: [
      'Clean, readable file names after upload, such as "Passport - John - 2025-03-17.pdf" or "Deed & Dolil - Plot 2 - 2023-2029.pdf". Scanner and WhatsApp noise is removed, and two files never share a name.',
      'Preview inside the app, no download: PDF pages with zoom, photos, and the text of Word files. Use the eye button, double-click a file, or Preview.',
      'Tick one or many files (also in the Review queue) and Move them to any category, or type a new category name to make your own. Files already in Google Drive move and rename there too.',
    ],
  ),
  ReleaseNote(
    version: '0.3.8',
    date: '2026-12-21',
    highlights: [
      'Apple-style glide everywhere: every mouse-wheel scroll in the app (lists, panels, settings, dialogs) now eases smoothly instead of jumping, and every dialog fades and rises in.',
      'Choose documents is more compact: search, folder and sort sit on one line, filters and select buttons stay on top while you scroll, and the file list gets more room.',
      'Word (.docx) letterheads and pads are accepted, and their header text is read. Letterhead and Seal & Signature folders now exist in personal vaults too.',
    ],
  ),
  ReleaseNote(
    version: '0.3.7',
    date: '2026-12-21',
    highlights: [
      'Letterhead, company pad, seal and signature files are now recognised: two new company folders, "Letterhead & Pad" and "Seal & Signature", under the Business smart folder.',
      'Folder scan no longer hides small seal or signature images as "tiny icons" when their name says what they are, and a scanned blank pad with only contact lines goes to Letterhead for review.',
      'Camera scan keeps colour by default, so blue seals, logos and signatures stay visible; black-and-white and original photo are still one tap away.',
    ],
  ),
  ReleaseNote(
    version: '0.3.6',
    date: '2026-12-21',
    highlights: [
      'Mobile web fallback for "Scan a folder": Android and iPhone browsers automatically open the multi-select Gallery / File Manager picker instead of stalling on unsupported folder inputs.',
      'Native Android APK now supports real recursive phone folder scanning via Android Storage Access Framework (SAF / ACTION_OPEN_DOCUMENT_TREE) with 1-file-at-a-time streaming and zero broad storage permissions.',
    ],
  ),
  ReleaseNote(
    version: '0.3.5',
    date: '2026-12-21',
    highlights: [
      'Automatic update detection: whenever a new release is deployed, a compact "Update & reload" popup appears at the bottom so you can clear stale app cache and reload with one click (your vault files stay safe).',
      'One-time "What\'s new" board after updates, plus "Check for update", "What\'s new", and "Clear cache & reload" controls under Settings → App.',
    ],
  ),
  ReleaseNote(
    version: '0.3.4',
    date: '2026-12-21',
    highlights: [
      'Smart Folder Importer v2 for large folders (10,000+ files): instant Smart Docs / PDF / Image / Recent 30d filter chips, sorting (Smart match, Newest, Largest, Name), subfolder selector, and "In vault" duplicate pre-hints.',
      'Low-RAM 1-file-at-a-time streaming intake (up to 500 files / 512 MiB), 3–5× faster OCR with automatic image downscaling & tiny-icon skip, batched saves, and a live progress bar with Cancel.',
    ],
  ),
  ReleaseNote(
    version: '0.3.3',
    date: '2026-12-21',
    highlights: [
      'Added WebDAV / Nextcloud (Self-hosted / Office NAS) with SHA-256 readback verification and Dropbox (API v2 with content_hash verification) to Multi-Cloud Storage Manager.',
      'Native Windows & Android builds now support Web-compatible SDEC v1 AES-256-GCM encrypted backups (.smartdocs.enc).',
    ],
  ),
  ReleaseNote(
    version: '0.3.2',
    date: '2026-12-21',
    highlights: [
      'Team Vault Role-Based Privacy: sensitive categories (NID, Passport, Bank, Medical, Deed, Visa, Birth/Marriage, Identity) are enforced as Owner & Admin only via Supabase RLS.',
    ],
  ),
  ReleaseNote(
    version: '0.3.1',
    date: '2026-12-21',
    highlights: [
      'Multi-Cloud Storage Manager with Primary & Secondary backup cloud selection, OneDrive AppFolder category filing, Team Vault OCR privacy policy, client-side AES-256-GCM encrypted backups, Google Drive in-app restore, and compact desktop notifications.',
    ],
  ),
];
