import type { Metadata } from "next";
import "./app.css";

// The signed-in app is private: never indexed, and its address is the same for everyone.
export const metadata: Metadata = {
  title: "Mi cuenta",
  robots: { index: false, follow: false },
};

export default function AppLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return children;
}
