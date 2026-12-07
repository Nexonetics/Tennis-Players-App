'use client';

import React, { useState } from 'react';
import { Lock, Mail } from 'lucide-react';
import { AuthField, FormMessage, SubmitButton, isValidEmail } from './AuthShell';

type Errors = Partial<Record<'email' | 'password', string>>;

export const LoginForm: React.FC = () => {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [remember, setRemember] = useState(false);
  const [errors, setErrors] = useState<Errors>({});
  const [message, setMessage] = useState('');

  const handleSubmit = (e: React.FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    const next: Errors = {};
    if (!isValidEmail(email)) next.email = 'Enter a valid email address.';
    if (!password) next.password = 'Enter your password.';
    setErrors(next);
    if (Object.keys(next).length) {
      setMessage('');
      return;
    }
    // TODO: call the login API with { email, password, remember }.
    setMessage('Login is not connected to the server yet.');
  };

  return (
    <form onSubmit={handleSubmit} noValidate className="flex flex-col gap-4">
      {message && <FormMessage>{message}</FormMessage>}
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
          onClick={() => setMessage('Password reset is not available yet.')}
          className="font-medium text-[#FA2E72] hover:text-[#E02263] transition-colors rounded"
        >
          Forgot Password?
        </button>
      </div>
      <SubmitButton>Login</SubmitButton>
    </form>
  );
};
