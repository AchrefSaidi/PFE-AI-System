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

  if (loading) return <p>Loading...</p>;
  if (error) return <p>{error}</p>;
  if (!request) return <p>Request not found.</p>;

  return (
    <div className="text-gray-800">
      <h2 className="text-2xl font-semibold mb-4">Request Details</h2>
      <p className="text-lg">{request.input}</p>
      <p className="text-sm text-gray-500">{request.created_at}</p>
      <button
        onClick={handleDelete}
        className="mt-4 bg-red-600 text-white px-4 py-2 rounded hover:bg-red-700 transition"
      >
        Delete Request
      </button>
    </div>
  );
};

export default RequestDetails;
