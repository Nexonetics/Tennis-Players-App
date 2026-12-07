'use client';

import React, { useState } from 'react';
import { useRouter } from 'next/navigation';
import { Lock, Mail } from 'lucide-react';
import { AuthField, FormMessage, SubmitButton, isValidEmail } from './AuthShell';
import { AuthApiError, login, useAuth } from '@/lib/auth';

type Errors = Partial<Record<'email' | 'password', string>>;
type Message = { tone: 'info' | 'error'; text: string } | null;

export const LoginForm: React.FC = () => {
  const router = useRouter();
  const { user } = useAuth();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [remember, setRemember] = useState(false);
  const [errors, setErrors] = useState<Errors>({});
  const [message, setMessage] = useState<Message>(null);
  const [submitting, setSubmitting] = useState(false);

  const handleSubmit = async (e: React.FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    const next: Errors = {};
    if (!isValidEmail(email)) next.email = 'Enter a valid email address.';
    if (!password) next.password = 'Enter your password.';
    setErrors(next);
    setMessage(null);
    if (Object.keys(next).length) return;

    setSubmitting(true);
    try {
      await login(email.trim(), password, remember);
      router.replace('/');
      // Stay in the submitting state while the home page loads.
    } catch (err) {
      setMessage({ tone: 'error', text: err instanceof AuthApiError ? err.message : 'Something went wrong. Please try again.' });
      setSubmitting(false);
    }
  };

  return (
    <form onSubmit={handleSubmit} noValidate className="flex flex-col gap-4">
      {message ? (
        <FormMessage tone={message.tone}>{message.text}</FormMessage>
      ) : (
        user && !submitting && <FormMessage>You&apos;re signed in as {user.name}. Log in again to switch accounts.</FormMessage>
      )}
      <AuthField
        label="Email Address"
        icon={Mail}
        type="email"
        name="email"
        autoComplete="email"
        value={email}
        onChange={(e) => setEmail(e.target.value)}
        error={errors.email}
      />
      <AuthField
        label="Password"
        icon={Lock}
        type="password"
        name="password"
        autoComplete="current-password"
        value={password}
        onChange={(e) => setPassword(e.target.value)}
        error={errors.password}
      />
      <div className="flex items-center justify-between gap-3 text-sm">
        <label className="flex items-center gap-2 text-slate-700 cursor-pointer select-none">
          <input
            type="checkbox"
            name="remember"
            checked={remember}
            onChange={(e) => setRemember(e.target.checked)}
            className="w-4 h-4 rounded border-slate-300 accent-[#FA2E72] cursor-pointer"
          />
          Remember me
        </label>
        <button
          type="button"
          onClick={() => setMessage({ tone: 'info', text: 'Password reset is not available yet.' })}
          className="font-medium text-[#FA2E72] hover:text-[#E02263] transition-colors rounded"
        >
          Forgot Password?
        </button>
      </div>
      <SubmitButton loading={submitting}>{submitting ? 'Logging in…' : 'Login'}</SubmitButton>
    </form>
  );
};
