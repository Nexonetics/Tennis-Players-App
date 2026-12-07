'use client';

import React, { useState } from 'react';
import { Lock, Mail, User } from 'lucide-react';
import { AuthField, FormMessage, SubmitButton, isValidEmail } from './AuthShell';

type Field = 'name' | 'email' | 'password' | 'confirm';
type Errors = Partial<Record<Field, string>>;

const MIN_PASSWORD = 8;

export const RegisterForm: React.FC = () => {
  const [values, setValues] = useState<Record<Field, string>>({ name: '', email: '', password: '', confirm: '' });
  const [errors, setErrors] = useState<Errors>({});
  const [message, setMessage] = useState('');

  const bind = (field: Field) => ({
    value: values[field],
    onChange: (e: React.ChangeEvent<HTMLInputElement>) => setValues((v) => ({ ...v, [field]: e.target.value })),
    error: errors[field],
  });

  const handleSubmit = (e: React.FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    const next: Errors = {};
    if (values.name.trim().length < 2) next.name = 'Enter your full name.';
    if (!isValidEmail(values.email)) next.email = 'Enter a valid email address.';
    if (values.password.length < MIN_PASSWORD) next.password = `Use at least ${MIN_PASSWORD} characters.`;
    if (!values.confirm) next.confirm = 'Confirm your password.';
    else if (values.confirm !== values.password) next.confirm = 'Passwords do not match.';
    setErrors(next);
    if (Object.keys(next).length) {
      setMessage('');
      return;
    }
    // TODO: call the register API with { name, email, password }.
    setMessage('Registration is not connected to the server yet.');
  };

  return (
    <form onSubmit={handleSubmit} noValidate className="flex flex-col gap-4">
      {message && <FormMessage>{message}</FormMessage>}
      <AuthField label="Full Name" icon={User} name="name" autoComplete="name" {...bind('name')} />
      <AuthField label="Email Address" icon={Mail} type="email" name="email" autoComplete="email" {...bind('email')} />
      <AuthField label="Password" icon={Lock} type="password" name="password" autoComplete="new-password" {...bind('password')} />
      <AuthField label="Confirm Password" icon={Lock} type="password" name="confirm" autoComplete="new-password" {...bind('confirm')} />
      <SubmitButton>Register</SubmitButton>
    </form>
  );
};
