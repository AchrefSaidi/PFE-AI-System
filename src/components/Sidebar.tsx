import React from "react";
import HistoryList from "./HistoryList";

const Sidebar = () => {
  return (
    <div className="w-1/4 p-6 bg-gradient-to-b from-gray-800 to-gray-900 text-white h-screen sticky top-0">
      <h2 className="text-2xl font-semibold mb-6">Request History</h2>
      <HistoryList />
    </div>
  );
};

export default Sidebar;
