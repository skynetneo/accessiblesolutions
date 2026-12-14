"use client";

import Link from "next/link";
import { DocumentBuilder } from "@/components/career/DocumentBuilder";
import { FloatingDock } from "@/components/ui/floating-dock";
import { IconHome, IconFileText, IconUser } from "@tabler/icons-react";

export default function CareerPrepPage() {
    const dockItems = [
        { title: "Dashboard", href: "/", icon: <IconHome className="h-full w-full text-neutral-500 dark:text-neutral-300" /> },
        { title: "Career Prep", href: "/career-prep", icon: <IconFileText className="h-full w-full text-neutral-500 dark:text-neutral-300" /> },
        { title: "Profile", href: "#", icon: <IconUser className="h-full w-full text-neutral-500 dark:text-neutral-300" /> },
    ];
    return (
        <div className="relative min-h-screen bg-[var(--color-bg)] flex flex-col">
            <header className="w-full flex justify-between items-center p-6 max-w-7xl mx-auto absolute top-0 left-0 right-0 z-10 pointer-events-none">
                 <div className="sidebar-header pointer-events-auto">
                          <h1 className="logo text-3xl">Praxis</h1>
                 </div>
                 <Link href="/" className="pointer-events-auto px-4 py-2 bg-[rgba(255,255,255,0.05)] rounded-lg text-sm text-[var(--color-text)] hover:bg-[rgba(255,255,255,0.1)] transition flex items-center gap-2">
                     <span>◭</span> Back to Nexus
                 </Link>
            </header>
            <main className="flex-1 flex flex-col gap-8 w-full max-w-5xl mx-auto px-6 pt-24 pb-24">
                <section aria-labelledby="oregon-dsp-heading" className="rounded-lg border border-[var(--color-border)] p-6 text-[var(--color-text)]">
                    <h2 id="oregon-dsp-heading" className="text-xl font-semibold">Explore direct support work in Oregon</h2>
                    <p className="mt-3 text-sm text-[var(--color-text-secondary)]">
                        Direct support professionals help people with intellectual and developmental disabilities.
                        Explore Oregon&apos;s official training resources and workforce research:
                    </p>
                    <ul className="mt-3 list-disc space-y-2 pl-5 text-sm">
                        <li>
                            <a className="underline" href="https://www.oregon.gov/odhs/providers-partners/idd/Pages/training.aspx">
                                Oregon ODHS I/DD provider training resources
                            </a>{" "}— some course links require a Workday Learning account.
                        </li>
                        <li>
                            <a className="underline" href="https://digitalcollections.library.oregon.gov/nodes/view/315005">
                                Oregon DSP workforce report
                            </a>{" "}— published in 2025 using 2023 survey data on residential supports; not current job listings.
                        </li>
                    </ul>
                    <p className="mt-3 text-sm text-[var(--color-text-secondary)]">
                        Job matching, eligibility checks, and credential verification are not available here.
                    </p>
                </section>
                <section className="w-full h-[70vh]">
                    <DocumentBuilder />
                </section>
            </main>
            {/* Adding the elegant floating dock */}
            <div className="fixed bottom-6 left-1/2 -translate-x-1/2 z-[100] w-fit">
                <FloatingDock
                    items={dockItems}
                />
            </div>
        </div>
    );
}
