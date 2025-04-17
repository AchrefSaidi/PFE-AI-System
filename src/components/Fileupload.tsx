"use client";
import { useState } from "react";
import { UploadCloud, File as FileIcon } from "lucide-react";

export default function FileUpload() {
  const [files, setFiles] = useState<File[]>([]);
  const [uploading, setUploading] = useState(false);
  const [messages, setMessages] = useState<
    { fileName: string; status: string }[]
  >([]);

  const handleFileChange = (event: React.ChangeEvent<HTMLInputElement>) => {
    const selectedFiles = event.target.files
      ? Array.from(event.target.files)
      : [];

    const validFiles = selectedFiles.filter((file) => {
      if (file.type !== "application/pdf") {
        setMessages((prev) => [
          ...prev,
          { fileName: file.name, status: "❌ Only PDF files are allowed." },
        ]);
        return false;
      }
      if (file.size > 20 * 1024 * 1024) {
        setMessages((prev) => [
          ...prev,
          {
            fileName: file.name,
            status: "⚠️ File size must be less than 20MB.",
          },
        ]);
        return false;
      }
      return true;
    });

    setFiles(validFiles);
    setMessages(
      validFiles.map((file) => ({ fileName: file.name, status: "Pending" }))
    );

    if (selectedFiles.length > validFiles.length) {
      alert("Some files were rejected (only PDFs under 20MB are allowed).");
    }
  };

  const uploadFiles = async () => {
    if (!files.length) return;
    setUploading(true);
    setMessages(
      files.map((file) => ({ fileName: file.name, status: "Uploading..." }))
    );

    try {
      const queryParams = files
        .map((file) => `files=${encodeURIComponent(file.name)}:${file.type}`)
        .join("&");
      const res = await fetch(`/api/upload-url?${queryParams}`);
      const { signedUrls } = await res.json();

      if (!signedUrls || !signedUrls.length)
        throw new Error("Failed to get upload URLs");

      await Promise.all(
        signedUrls.map(
          async ({
            fileName,
            signedUrl,
          }: {
            fileName: string;
            signedUrl: string;
          }) => {
            const file = files.find((f) => f.name === fileName);
            if (!file) return;

            const uploadRes = await fetch(signedUrl, {
              method: "PUT",
              body: file,
              headers: { "Content-Type": file.type },
            });

            setMessages((prev) =>
              prev.map((msg) =>
                msg.fileName === fileName
                  ? {
                      ...msg,
                      status: uploadRes.ok
                        ? "✅ Upload successful!"
                        : "❌ Upload failed",
                    }
                  : msg
              )
            );
          }
        )
      );

      setFiles([]);
    } catch (error) {
      console.error("Upload error:", error);
      setMessages((prev) =>
        prev.map((msg) => ({ ...msg, status: "❌ Upload failed. Try again." }))
      );
    } finally {
      setUploading(false);
    }
  };

  return (
    <div className="p-6 border border-gray-200 shadow-md rounded-xl bg-gray-900 max-w-md mx-auto text-center text-white">
      <h2 className="text-xl font-semibold mb-4">Upload PDFs</h2>

      <label className="cursor-pointer w-full border-2 border-dashed border-gray-600 p-6 rounded-lg flex flex-col items-center justify-center hover:border-gray-400 transition">
        <UploadCloud className="w-10 h-10 text-gray-400" />
        <span className="mt-2 text-gray-300">
          {files.length ? "Change Files" : "Click to select files"}
        </span>
        <input
          type="file"
          accept="application/pdf"
          multiple
          className="hidden"
          onChange={handleFileChange}
        />
      </label>

      {files.length > 0 && (
        <div className="mt-4 space-y-2 text-sm text-gray-300">
          {files.map((file) => (
            <div key={file.name} className="flex items-center gap-2">
              <FileIcon className="w-4 h-4 text-gray-400" /> {file.name}
            </div>
          ))}
        </div>
      )}

      <button
        onClick={uploadFiles}
        disabled={!files.length || uploading}
        className={`mt-6 w-full px-4 py-2 text-white rounded-lg transition ${
          uploading
            ? "bg-gray-600 cursor-not-allowed"
            : "bg-blue-500 hover:bg-blue-600"
        }`}
      >
        {uploading ? "Uploading..." : "Upload"}
      </button>

      {messages.length > 0 && (
        <div className="mt-4 text-sm space-y-1">
          {messages.map(({ fileName, status }) => (
            <p
              key={fileName}
              className={
                status.includes("❌") ? "text-red-400" : "text-green-400"
              }
            >
              {status}
            </p>
          ))}
        </div>
      )}
    </div>
  );
}
