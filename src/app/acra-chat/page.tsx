"use client";

import { useState } from "react";
import ReactMarkdown from "react-markdown";
import { Send, Upload, FileSpreadsheet } from "lucide-react";

export default function AcraChatPage() {
  const [input, setInput] = useState("");
  const [surveyName, setSurveyName] = useState("");
  const [messages, setMessages] = useState<{ role: string; content: string }[]>(
    []
  );
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState("");

  const handleSubmit = async () => {
    if (!input.trim()) return;

    const newMessage = { role: "user", content: input };
    setMessages((prev) => [...prev, newMessage]);
    setLoading(true);
    setError("");

    try {
      const res = await fetch("/api/bedrock/acra", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ message: input }),
      });

      const data = await res.json();

      if (res.ok && data?.response) {
        setMessages((prev) => [
          ...prev,
          { role: "agent", content: data.response },
        ]);
      } else {
        throw new Error(data?.error || "Unexpected error");
      }

      setInput("");
    } catch (err) {
      console.error(err);
      setError("❌ Something went wrong while contacting the agent.");
    } finally {
      setLoading(false);
    }
  };

  const handleGenerateExcel = async () => {
    if (!surveyName.trim()) {
      setError("Please enter a valid survey name before generating Excel.");
      return;
    }

    const generateExcelPrompt = `Please coordinate the complete survey analysis and certification compliance workflow for survey ${surveyName} :Survey Analysis (ACRA Agent):Call analyzeSurvey to process the survey and perform SDF analysis. Use chunked processing: repeatedly call fetchAgentData and storeSuggestions until all missing requirements are addressed. After all suggestions are stored, call generateSurvey to produce the consolidated Excel file with survey insights.
Certification Compliance (DBI Agent):Send the generated Excel file to the DBI agent. Call checkCompliance to perform multi-certification compliance analysis. Enhance the Excel file with compliance results, gap analysis, and recommendations.
Final Output:Return the enhanced Excel file containing both survey insights and multi-certification compliance analysis.`;

    const newMessage = { role: "user", content: generateExcelPrompt };
    setMessages((prev) => [...prev, newMessage]);
    setLoading(true);
    setError("");

    try {
      const res = await fetch("/api/bedrock/acra", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ message: generateExcelPrompt }),
      });

      const data = await res.json();

      if (res.ok && data?.response) {
        setMessages((prev) => [
          ...prev,
          { role: "agent", content: data.response },
        ]);
      } else {
        throw new Error(data?.error || "Unexpected error");
      }
    } catch (err) {
      console.error(err);
      setError("❌ Failed to generate Excel via agent.");
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="min-h-screen flex flex-col items-center p-6 bg-transparent backdrop-blur-sm">
      <main className="w-full max-w-3xl flex flex-col flex-grow bg-white/10 backdrop-blur-xl rounded-2xl shadow-xl p-6 space-y-4">
        <h1 className="text-3xl font-bold text-center text-white mb-4">
          🌿 ACRA Expert Chat
        </h1>
        <div className="mb-4 flex flex-col sm:flex-row items-center gap-2">
          <label
            htmlFor="surveyName"
            className="text-sm text-gray-700 font-medium"
          >
            Survey Name:
          </label>
          <input
            id="surveyName"
            type="text"
            value={surveyName}
            onChange={(e) => setSurveyName(e.target.value)}
            placeholder="e.g. 2024_survey_en_0010g00001lQzcfAAC-355182"
            className="flex-grow px-3 py-1.5 border border-gray-300 rounded-md text-sm text-gray-800 focus:outline-none focus:ring-1 focus:ring-blue-500 bg-white shadow-sm"
            disabled={loading}
          />
        </div>

        <div className="mb-4 flex flex-col sm:flex-row items-center gap-2">
          <label
            htmlFor="surveyName"
            className="text-sm text-white font-medium"
          >
            Survey Name:
          </label>
          <input
            id="surveyName"
            type="text"
            value={surveyName}
            onChange={(e) => setSurveyName(e.target.value)}
            placeholder="e.g. 2024_survey_en_0010g00001lQzcfAAC-355182"
            className="flex-grow px-3 py-1.5 rounded-md text-sm text-white bg-white/20 border border-white/30 placeholder-white/70 focus:outline-none focus:ring-1 focus:ring-white"
            disabled={loading}
          />
        </div>
        <div className="flex flex-col gap-4 overflow-y-auto flex-grow mb-6">
          {messages.map((msg, idx) => (
            <div
              key={idx}
              className={`whitespace-pre-wrap max-w-2xl px-5 py-3 rounded-lg backdrop-blur ${
                msg.role === "user"
                  ? "self-end bg-blue-800/70 text-white"
                  : "self-start bg-white/60 text-gray-900"
              }`}
            >
              <ReactMarkdown>{msg.content}</ReactMarkdown>
            </div>
          ))}
        </div>

        {loading && <p className="text-white mb-4">Loading response...</p>}
        {error && <p className="text-red-400 font-semibold mb-4">{error}</p>}

        <div className="bg-white/20 border border-white/30 rounded-xl p-2 flex items-end space-x-2 backdrop-blur-lg">
          <textarea
            placeholder="Ask the ACRA agent something..."
            value={input}
            onChange={(e) => setInput(e.target.value)}
            onKeyDown={(e) =>
              e.key === "Enter" && !e.shiftKey && handleSubmit()
            }
            rows={2}
            className="flex-grow resize-none border-none focus:ring-0 focus:outline-none text-sm text-white placeholder-white/60 bg-transparent pt-2 leading-tight"
            disabled={loading}
          />

          <button
            onClick={handleSubmit}
            disabled={loading || !input.trim()}
            className="rounded-lg p-2 bg-blue-500 hover:bg-blue-600 text-white disabled:opacity-50 transition-colors"
            title="Send Message"
          >
            <Send className="w-5 h-5" />
          </button>

          <button
            onClick={handleGenerateExcel}
            disabled={loading}
            className="rounded-lg p-2 bg-green-500 hover:bg-green-600 text-white disabled:opacity-50 transition-colors"
            title="Generate Excel"
          >
            <FileSpreadsheet className="w-5 h-5" />
          </button>

          <button
            onClick={() =>
              (window.location.href = "/admin/knowledgebase/upload")
            }
            className="rounded-lg p-2 bg-white/30 hover:bg-white/40 text-white transition-colors"
            title="Upload Document"
          >
            <Upload className="w-5 h-5" />
          </button>
        </div>
      </main>
    </div>
  );
}
