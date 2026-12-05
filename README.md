# 🏗️ MTU SMMS

> Smart Maintenance Management System for Mountain Top University

![Status](https://img.shields.io/badge/status-production--ready-success)

---

## 🚀 Quick Start

1. **Database**: Run `supabase_schema.sql` in Supabase SQL Editor
2. **Environment**: Copy `.env.example` → `.env` and fill credentials
3. **Install**: `npm install && npm run dev`

📖 **Full setup guide: [SECURITY.md](./SECURITY.md)**

---

## ✨ Features

**Users**: Report issues, track status, verify fixes, in-ticket chat  
**Technicians**: AI-powered repair guides, smart job assignment, department-based routing  
**Admins**: Analytics, user management, escalation monitoring, oversight  

**Recent Additions (April 2026)**:
- **Ticket Chat** - Real-time messaging on tickets
- **AI Categorization** - Automatic ticket categorization
- **Departments & Verification** - Department assignments with verification workflow
- **Duplicate Detection** - Automatic detection of similar tickets
- **Multi-Channel Notifications** - Email, push, and SMS notifications
- **Auto-Escalation** - Cron-based escalation for stale verified tickets
- **Student Access Codes** - Alternative authentication for students

---

## 🛠️ Stack

React 19 • Vite • Supabase • Tailwind • Gemini AI • EmailJS

---

## 📚 Docs

- **[SECURITY.md](./SECURITY.md)** - Setup & security guide
- **[VAPID_SETUP.md](./VAPID_SETUP.md)** - Push notifications setup

---

## 🔐 Security

✅ RLS • Rate limiting • PKCE • Input validation • Error boundaries

See [SECURITY.md](./SECURITY.md)

---

## 📄 License

This project is licensed under the MIT License — see the [LICENSE](./LICENSE) file for details.

---

**Built with ❤️ | Last Updated: April 2026**
