'use client';

import React, { useState } from 'react';
import { useRouter } from 'next/navigation';
import { Lock, Mail, User } from 'lucide-react';
import { AuthField, FormMessage, SubmitButton, isValidEmail } from './AuthShell';
import { AuthApiError, register } from '@/lib/auth';

type Field = 'name' | 'email' | 'password' | 'confirm';
type Errors = Partial<Record<Field, string>>;

// Must match the backend (app/services/auth_service.py).
const MIN_PASSWORD = 8;
const MAX_PASSWORD_BYTES = 72;

export const RegisterForm: React.FC = () => {
  const router = useRouter();
  const [values, setValues] = useState<Record<Field, string>>({ name: '', email: '', password: '', confirm: '' });
  const [errors, setErrors] = useState<Errors>({});
  const [message, setMessage] = useState('');
  const [submitting, setSubmitting] = useState(false);

  const bind = (field: Field) => ({
    value: values[field],
    onChange: (e: React.ChangeEvent<HTMLInputElement>) => setValues((v) => ({ ...v, [field]: e.target.value })),
    error: errors[field],
  });

  const handleSubmit = async (e: React.FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    const next: Errors = {};
    if (values.name.trim().length < 2) next.name = 'Enter your full name.';
    if (!isValidEmail(values.email)) next.email = 'Enter a valid email address.';
    if (values.password.length < MIN_PASSWORD) next.password = `Use at least ${MIN_PASSWORD} characters.`;
    else if (new TextEncoder().encode(values.password).length > MAX_PASSWORD_BYTES)
      next.password = `Use at most ${MAX_PASSWORD_BYTES} characters.`;
    if (!values.confirm) next.confirm = 'Confirm your password.';
    else if (values.confirm !== values.password) next.confirm = 'Passwords do not match.';
    setErrors(next);
    setMessage('');
    if (Object.keys(next).length) return;

    setSubmitting(true);
    try {
      await register(values.name.trim(), values.email.trim(), values.password);
      router.replace('/');
      // Stay in the submitting state while the home page loads.
    } catch (err) {
      const text = err instanceof AuthApiError ? err.message : 'Something went wrong. Please try again.';
      // A taken email belongs next to the email field; anything else goes above the form.
      if (err instanceof AuthApiError && err.status === 409) setErrors({ email: text });
      else setMessage(text);
      setSubmitting(false);
    }
  };

  return (
    <form onSubmit={handleSubmit} noValidate className="flex flex-col gap-4">
      {message && <FormMessage tone="error">{message}</FormMessage>}
      <AuthField label="Full Name" icon={User} name="name" autoComplete="name" {...bind('name')} />
      <AuthField label="Email Address" icon={Mail} type="email" name="email" autoComplete="email" {...bind('email')} />
      <AuthField label="Password" icon={Lock} type="password" name="password" autoComplete="new-password" {...bind('password')} />
      <AuthField label="Confirm Password" icon={Lock} type="password" name="confirm" autoComplete="new-password" {...bind('confirm')} />
      <SubmitButton loading={submitting}>{submitting ? 'Creating account…' : 'Register'}</SubmitButton>
    </form>
  );
};
