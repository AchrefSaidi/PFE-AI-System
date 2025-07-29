"use client";
import { useState } from "react";
import { UploadCloud } from "lucide-react";

type Meta = {
  agent_type: string;
  region: string;
  crop_type: string;
  document_type: string;
  topic: string;
  certification: string;
  language: string;
};

export default function FileUpload() {
  const [files, setFiles] = useState<File[]>([]);
  const [meta, setMeta] = useState<Meta>({
    agent_type: "",
    region: "",
    crop_type: "",
    document_type: "",
    topic: "",
    certification: "",
    language: "",
  });
  const [messages, setMessages] = useState<string[]>([]);
  const [uploading, setUploading] = useState(false);

  function handleMetaChange(
    e: React.ChangeEvent<HTMLSelectElement | HTMLInputElement>
  ) {
    const { name, value } = e.target;
    setMeta((m) => ({ ...m, [name]: value }));
  }

  const handleFileChange = (e: React.ChangeEvent<HTMLInputElement>) => {
    setFiles(e.target.files ? Array.from(e.target.files) : []);
    setMessages([]);
  };

  const uploadAll = async () => {
    if (!files.length) return alert("No files selected");

    for (const req of [
      "agent_type",
      "region",
      "crop_type",
      "document_type",
      "language",
    ] as (keyof Meta)[]) {
      if (!meta[req]) {
        return alert(`Please select ${req.replace("_", " ")}`);
      }
    }

    setUploading(true);
    setMessages([]);

    const filesParams = files
      .map((f) => `files=${encodeURIComponent(f.name)}:${f.type}`)
      .join("&");
    const metaParams = Object.entries(meta)
      .map(([k, v]) => `${k}=${encodeURIComponent(v)}`)
      .join("&");

    const resp = await fetch(`/api/upload-url?${filesParams}&${metaParams}`);
    const { signedUrls } = await resp.json();

    await Promise.all(
      signedUrls.map(
        async ({
          fileName,
          signedUrl,
          metadataUrl,
        }: {
          fileName: string;
          signedUrl: string;
          metadataUrl: string;
        }) => {
          const file = files.find((f) => f.name === fileName)!;
          const upRes = await fetch(signedUrl, {
            method: "PUT",
            body: file,
            headers: { "Content-Type": file.type },
          });
          if (!upRes.ok) {
            setMessages((m) => [...m, `${fileName}: ❌ upload failed`]);
            return;
          }

          const metaBody = JSON.stringify(
            {
              metadataAttributes: {
                ...meta,
                originalFileName: fileName,
                uploadedAt: new Date().toISOString(),
              },
            },
            null,
            2
          );
          const mdRes = await fetch(metadataUrl, {
            method: "PUT",
            body: metaBody,
            headers: { "Content-Type": "application/json" },
          });
          if (!mdRes.ok) {
            setMessages((m) => [
              ...m,
              `${fileName}: ⚠️ metadata upload failed`,
            ]);
            return;
          }

          setMessages((m) => [
            ...m,
            `${fileName}: ✅ uploaded & metadata saved`,
          ]);
        }
      )
    );

    setUploading(false);
    setFiles([]);
  };

  return (
    <div className="p-6 max-w-2xl mx-auto mt-10 rounded-2xl border border-white/10 bg-white/5 backdrop-blur shadow-lg text-white">
      <h2 className="text-3xl font-bold mb-6">Upload Files + Metadata</h2>

      <div className="grid grid-cols-1 gap-4 mb-6">
        {(
          [
            ["agent_type", "Agent type…"],
            ["region", "Region…"],
            ["crop_type", "Crop type…"],
            ["document_type", "Doc type…"],
            ["topic", "Topics (comma separated)…"],
            ["certification", "Certifications (comma)…"],
            ["language", "Language…"],
          ] as [keyof Meta, string][]
        ).map(([name, placeholder]) =>
          name === "topic" || name === "certification" ? (
            <input
              key={name}
              name={name}
              placeholder={placeholder}
              value={meta[name]}
              onChange={handleMetaChange}
              className="p-2 bg-white/10 text-white rounded border border-white/10 placeholder-white/50"
            />
          ) : (
            <select
              key={name}
              name={name}
              value={meta[name]}
              onChange={handleMetaChange}
              className="p-2 bg-white/10 text-white rounded border border-white/10"
            >
              <option value="">{placeholder}</option>
              {name === "agent_type" && (
                <>
                  <option value="acra">ACRA</option>
                  <option value="dbi">DBI</option>
                  <option value="shared">Shared</option>
                </>
              )}
              {name === "region" && (
                <>
                  <option value="east_africa">East Africa</option>
                  <option value="central_america">Central America</option>
                  <option value="global">Global</option>
                </>
              )}
              {name === "crop_type" && (
                <>
                  <option value="coffee">Coffee</option>
                  <option value="maize">Maize</option>
                  <option value="multi-crop">Multi-crop</option>
                  <option value="general">General</option>
                </>
              )}
              {name === "document_type" && (
                <>
                  <option value="best_practices">Best Practices</option>
                  <option value="survey">Survey</option>
                  <option value="report">Report</option>
                  <option value="template">Template</option>
                  <option value="framework">Framework</option>
                  <option value="guideline">Guideline</option>
                </>
              )}
              {name === "language" && (
                <>
                  <option value="en">English</option>
                  <option value="es">Spanish</option>
                  <option value="fr">French</option>
                </>
              )}
            </select>
          )
        )}
      </div>

      <label className="block mb-6 border-2 border-dashed border-white/20 p-6 cursor-pointer rounded-xl hover:border-white/40 transition">
        <UploadCloud className="mx-auto mb-2 text-white/40" />
        <p className="text-center text-white/60">
          {files.length
            ? "Change SDF files (.xlsx)"
            : "Click to select SDF Excel files"}
        </p>
        <input
          type="file"
          accept=".xlsx"
          multiple
          className="hidden"
          onChange={handleFileChange}
        />
      </label>

      <button
        onClick={uploadAll}
        disabled={uploading}
        className={`w-full py-2 rounded-xl font-semibold transition ${
          uploading
            ? "bg-white/20 text-white/50 cursor-not-allowed"
            : "bg-blue-600 hover:bg-blue-700 text-white"
        }`}
      >
        {uploading ? "Uploading…" : "Upload & Save Metadata"}
      </button>

      {messages.length > 0 && (
        <ul className="mt-6 space-y-2 text-sm">
          {messages.map((m, i) => (
            <li
              key={i}
              className={
                m.includes("❌")
                  ? "text-red-400"
                  : m.includes("⚠️")
                    ? "text-yellow-400"
                    : "text-green-400"
              }
            >
              {m}
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
