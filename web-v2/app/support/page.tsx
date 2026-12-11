'use client';

import MainLayout from '@/components/layout/MainLayout';
import Link from 'next/link';

export default function SupportPage() {
  return (
    <MainLayout>
      <div className="max-w-[800px] mx-auto px-4 sm:px-6 py-10 text-[rgb(var(--color-text-primary))]">
        <h1 className="text-3xl font-bold mb-2">Support</h1>
        <p className="text-sm text-[rgb(var(--color-text-tertiary))] mb-6">MyChannel — Keonta Peat</p>

        <div className="space-y-6 text-[rgb(var(--color-text-secondary))] leading-relaxed">
          <section>
            <h2 className="text-lg font-bold text-[rgb(var(--color-text-primary))] mb-2">Contact</h2>
            <p>
              Email{' '}
              <a className="underline text-[rgb(var(--color-text-primary))]" href="mailto:support@mychannel.live">
                support@mychannel.live
              </a>
              . We reply to account, safety, and billing questions within 24 hours.
            </p>
          </section>
          <section>
            <h2 className="text-lg font-bold text-[rgb(var(--color-text-primary))] mb-2">Report content or a user</h2>
            <p>
              In the app, open the menu on any video, comment, Flick, or profile and choose Report.
              Choose Block to hide that person immediately. MyChannel has a zero-tolerance policy for
              objectionable content and abusive users. Reports are reviewed within 24 hours, and
              violating content is removed and accounts may be suspended or banned.
            </p>
          </section>
          <section>
            <h2 className="text-lg font-bold text-[rgb(var(--color-text-primary))] mb-2">Policies</h2>
            <p>
              <Link className="underline text-[rgb(var(--color-text-primary))]" href="/terms">Terms of Service</Link>
              {' · '}
              <Link className="underline text-[rgb(var(--color-text-primary))]" href="/privacy">Privacy Policy</Link>
              {' · '}
              <Link className="underline text-[rgb(var(--color-text-primary))]" href="/help">Help Center</Link>
            </p>
          </section>
        </div>
      </div>
    </MainLayout>
  );
}
