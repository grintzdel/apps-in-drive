import AppDriveCore
import SwiftUI

struct SettingsView: View {
  let settings: DriveSettings
  let hasKeys: Bool
  let onSave: (DriveSettings, StorageKeys?) async -> Bool
  let onCheck: () async -> Result<String, Error>
  let onImport: (String) async -> ImportedS3Remote?
  let onDeleteRemote: (String) async -> Void

  @State private var draft = DriveSettings.empty
  @State private var r2Address = ""
  @State private var accessKey = ""
  @State private var secret = ""
  @State private var status: (ok: Bool, text: String)?
  @State private var working = false
  @State private var importedRemote: String?
  @State private var showGuide = false

  var body: some View {
    Form {
      Section {
        Picker("Stockage des apps", selection: $draft.provider) {
          ForEach(Provider.allCases) { Text($0.label).tag($0) }
        }
        Picker("Taille max sur le Mac", selection: $draft.cacheMax) {
          ForEach(CacheSize.choices, id: \.self) { Text(CacheSize.label($0)).tag($0) }
        }
        .disabled(draft.provider == .icloud)
      } footer: {
        Text(footer).font(.caption).foregroundStyle(.secondary)
      }

      switch draft.provider {
      case .r2: r2Section
      case .s3: s3Section
      case .rclone: rcloneSection
      case .icloud: EmptyView()
      }

      if draft.needsKeys { keysSection }

      Section {
        HStack {
          Button(working ? "Vérification…" : "Enregistrer et tester") { Task { await saveAndCheck() } }
            .buttonStyle(.borderedProminent)
            .disabled(working || !isComplete)
          if let status {
            Label(status.text, systemImage: status.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
              .foregroundStyle(status.ok ? .green : .red)
          }
        }
        if let importedRemote, status?.ok == true {
          HStack {
            Text("Les clés sont maintenant dans le trousseau. Supprimer le remote « \(importedRemote) » de rclone.conf ?")
            Button("Supprimer") {
              Task {
                await onDeleteRemote(importedRemote)
                self.importedRemote = nil
              }
            }
          }
          .font(.callout)
        }
      }
    }
    .formStyle(.grouped)
    .onAppear(perform: load)
  }

  private var r2Section: some View {
    Section("Cloudflare R2") {
      DisclosureGroup("Comment créer le stockage R2 (10 min)", isExpanded: $showGuide) { R2GuideView() }
      TextField("Adresse S3", text: $r2Address, prompt: Text("https://<id>.r2.cloudflarestorage.com/appdrive"))
        .onChange(of: r2Address) { _, value in
          if let parsed = R2Address.parse(value), let bucket = parsed.bucket { draft.bucket = bucket }
        }
      TextField("Bucket", text: $draft.bucket, prompt: Text("appdrive"))
      if !r2Address.isEmpty && R2Address.parse(r2Address) == nil {
        Text("Adresse non reconnue : colle l'adresse S3 affichée par Cloudflare ou l'Account ID.")
          .font(.caption).foregroundStyle(.red)
      }
      Button("Importer depuis rclone (remote « r2 »)") { Task { await importRemote("r2") } }
    }
  }

  private var s3Section: some View {
    Section("Stockage S3 (Backblaze B2, Wasabi, Scaleway, AWS…)") {
      TextField("Adresse (endpoint)", text: $draft.endpoint, prompt: Text("https://s3.eu-central-003.backblazeb2.com"))
      TextField("Région", text: $draft.region, prompt: Text("eu-central-003"))
      TextField("Bucket", text: $draft.bucket)
    }
  }

  private var rcloneSection: some View {
    Section("Remote rclone") {
      TextField("Remote et dossier", text: $draft.remote, prompt: Text("monremote:appdrive"))
      Text("N'importe quel stockage configuré avec « rclone config » : Google Drive, Dropbox, OneDrive, SFTP…")
        .font(.caption).foregroundStyle(.secondary)
    }
  }

  private var keysSection: some View {
    Section {
      TextField("Access Key ID", text: $accessKey, prompt: Text(hasKeys ? "déjà enregistrée" : ""))
      SecureField("Secret Access Key", text: $secret, prompt: Text(hasKeys ? "déjà enregistrée" : ""))
    } header: {
      Text("Clés d'accès")
    } footer: {
      Text("Rangées dans le trousseau macOS, jamais dans un fichier.").font(.caption).foregroundStyle(.secondary)
    }
  }

  private var footer: String {
    switch draft.provider {
    case .icloud: "Les apps sont dans le dossier AppDrive d'iCloud Drive. macOS gère le cache : débit et espace libéré imprévisibles."
    default: "Les blocs lus restent sur le Mac jusqu'à cette taille. Au-delà, les plus anciens sont retirés."
    }
  }

  private var isComplete: Bool {
    let keysOK = hasKeys || (!accessKey.isEmpty && !secret.isEmpty)
    switch draft.provider {
    case .r2: return R2Address.parse(r2Address) != nil && !draft.bucket.isEmpty && keysOK
    case .s3: return !draft.endpoint.isEmpty && !draft.bucket.isEmpty && keysOK
    case .rclone: return draft.remote.contains(":") || draft.remote.hasPrefix("/")
    case .icloud: return true
    }
  }

  private func load() {
    draft = settings
    if settings.provider == .r2 { r2Address = settings.endpoint }
    showGuide = settings.provider != .r2 || !hasKeys
  }

  private func importRemote(_ name: String) async {
    guard let imported = await onImport(name) else {
      status = (false, "Pas de remote S3 « \(name) » dans rclone")
      return
    }
    r2Address = imported.endpoint
    accessKey = imported.accessKeyID
    secret = imported.secretAccessKey
    if draft.bucket.isEmpty { draft.bucket = "appdrive" }
    importedRemote = name
    status = (true, "Réglages importés, clique sur « Enregistrer et tester »")
  }

  private func saveAndCheck() async {
    working = true
    defer { working = false }
    var toSave = draft
    if toSave.provider == .r2, let parsed = R2Address.parse(r2Address) {
      toSave.endpoint = parsed.endpoint
      toSave.region = "auto"
    }
    let keys = accessKey.isEmpty || secret.isEmpty ? nil : StorageKeys(accessKeyID: accessKey, secretAccessKey: secret)
    guard await onSave(toSave, keys) else {
      status = (false, "Enregistrement impossible")
      return
    }
    accessKey = ""
    secret = ""
    switch await onCheck() {
    case .success(let text): status = (true, text.isEmpty ? "Connexion OK" : text)
    case .failure(let error): status = (false, error.localizedDescription)
    }
  }
}

struct R2GuideView: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      step(1, "Crée un compte Cloudflare", "Inscription avec e-mail et mot de passe. Ignore l'ajout d'un site ou d'un domaine.",
        link: ("Ouvrir dash.cloudflare.com", "https://dash.cloudflare.com/sign-up"))
      step(2, "Active R2", "Menu de gauche, Storage & databases → R2 Object Storage. Cloudflare demande un moyen de paiement ; jusqu'à 10 Go stockés, c'est gratuit, ensuite environ 0,015 $ par Go et par mois. Le téléchargement est gratuit.",
        link: ("Ouvrir R2", "https://dash.cloudflare.com/?to=/:account/r2/overview"))
      step(3, "Crée le bucket", "Create bucket → nom « appdrive », emplacement Automatic, classe Standard.", link: nil)
      step(4, "Crée une clé d'accès", "Sur la page R2 : Manage API tokens → Create API token. Permission « Object Read & Write », limitée au bucket « appdrive », durée Forever.", link: nil)
      step(5, "Colle les valeurs ici", "L'adresse S3 (https://….r2.cloudflarestorage.com), puis l'Access Key ID et la Secret Access Key. La Secret n'est affichée qu'une fois : ne ferme pas la page Cloudflare avant d'avoir enregistré.", link: nil)
    }
    .padding(.vertical, 6)
  }

  private func step(_ n: Int, _ title: String, _ text: String, link: (String, String)?) -> some View {
    HStack(alignment: .top, spacing: 10) {
      Text("\(n)").font(.headline).frame(width: 22, height: 22).background(.tint.opacity(0.15), in: Circle())
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.headline)
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        if let link, let url = URL(string: link.1) { Link(link.0, destination: url).font(.callout) }
      }
    }
  }
}
