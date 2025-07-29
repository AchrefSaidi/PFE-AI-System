"use client";

import { useState, useEffect } from "react";
import { usePathname, useRouter } from "next/navigation";

const RequestDetails = () => {
  const pathname = usePathname();
  const router = useRouter();
  const id = pathname?.split("/").pop();

  const [request, setRequest] = useState<{
    input: string;
    created_at: string;
  } | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (id) {
      const fetchRequest = async () => {
        setLoading(true);
        setError(null);
        try {
          const response = await fetch(`/api/requests/${id}`);
          if (!response.ok) {
            throw new Error("Request not found");
          }
          const data = await response.json();
          setRequest(data);
        } catch (error) {
          setError("Error fetching request details.");
        } finally {
          setLoading(false);
        }
      };

      fetchRequest();
    }
  }, [id]);

  const handleDelete = async () => {
    const confirmDelete = window.confirm(
      "Are you sure you want to delete this request?"
    );
    if (!confirmDelete || !id) return;

    try {
      const res = await fetch(`/api/requests/${id}`, { method: "DELETE" });
      if (res.ok) {
        window.dispatchEvent(new CustomEvent("requestDeleted", { detail: id }));
        alert("✅ Request deleted successfully!");
        router.push("/");
      } else {
        alert("❌ Failed to delete request.");
      }
    } catch (error) {
      console.error("Error deleting request:", error);
      alert("❌ Network error. Try again.");
    }
  };

  if (loading) return <p className="text-white">Loading...</p>;
  if (error) return <p className="text-red-500">{error}</p>;
  if (!request) return <p className="text-white">Request not found.</p>;

  return (
    <div className="p-6 text-white bg-black/5 backdrop-blur rounded-xl border border-white/10 shadow-md max-w-2xl mx-auto mt-10">
      <h2 className="text-3xl font-bold mb-6">Request Details</h2>
      <div className="mb-4">
        <p className="text-lg text-white/90 whitespace-pre-wrap">
          {request.input}
        </p>
        <p className="text-sm text-white/50 mt-2">
          Created at: {new Date(request.created_at).toLocaleString()}
        </p>
      </div>
      <button
        onClick={handleDelete}
        className="bg-red-600 hover:bg-red-700 transition text-white font-medium px-4 py-2 rounded shadow"
      >
        Delete Request
      </button>
    </div>
  );
};

export default RequestDetails;
