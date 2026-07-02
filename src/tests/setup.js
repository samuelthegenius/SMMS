import '@testing-library/jest-dom';
import { vi } from 'vitest';

// Mock import.meta.env
vi.mock('import.meta.env', () => ({
  DEV: true,
  VITE_SUPABASE_URL: 'https://test.supabase.co',
  VITE_SUPABASE_PUBLISHABLE_DEFAULT_KEY: 'test-key',
}));

// Mock URL.createObjectURL for jsdom
if (typeof window !== 'undefined') {
  window.URL.createObjectURL = vi.fn(() => 'blob:mock-url');
  window.URL.revokeObjectURL = vi.fn();

  // Node 22+ ships its own `localStorage`/`sessionStorage` globals that shadow
  // jsdom's in the vitest environment (where window === globalThis). Without
  // --localstorage-file, Node's localStorage is a non-functional stub, so
  // replace both with a working in-memory Storage implementation.
  class MemoryStorage {
    #store = new Map();
    get length() { return this.#store.size; }
    key(i) { return [...this.#store.keys()][i] ?? null; }
    getItem(k) { return this.#store.has(String(k)) ? this.#store.get(String(k)) : null; }
    setItem(k, v) { this.#store.set(String(k), String(v)); }
    removeItem(k) { this.#store.delete(String(k)); }
    clear() { this.#store.clear(); }
  }
  Object.defineProperty(globalThis, 'localStorage', { value: new MemoryStorage(), configurable: true });
  Object.defineProperty(globalThis, 'sessionStorage', { value: new MemoryStorage(), configurable: true });
}

vi.mock('../lib/supabase', () => ({
  supabase: {
    auth: {
      getSession: vi.fn(() => Promise.resolve({ data: { session: null } })),
      getUser: vi.fn(() => Promise.resolve({ data: { user: null } })),
      onAuthStateChange: vi.fn(() => ({ data: { subscription: { unsubscribe: vi.fn() } } })),
      signInWithPassword: vi.fn(() => Promise.resolve({ data: { user: {} }, error: null })),
      signUp: vi.fn(() => Promise.resolve({ data: { user: {} }, error: null })),
    },
    rpc: vi.fn(() => Promise.resolve({ data: null, error: null })),
    from: vi.fn(() => ({
      select: vi.fn(() => ({
        eq: vi.fn(() => ({
          single: vi.fn(() => Promise.resolve({ data: null, error: null })),
          order: vi.fn(() => Promise.resolve({ data: [], error: null })),
        })),
        order: vi.fn(() => Promise.resolve({ data: [], error: null })),
      })),
      insert: vi.fn(() => Promise.resolve({ data: null, error: null })),
      update: vi.fn(() => Promise.resolve({ data: null, error: null })),
    })),
    storage: {
      from: vi.fn(() => ({
        upload: vi.fn(() => Promise.resolve({ error: null })),
        getPublicUrl: vi.fn(() => ({ data: { publicUrl: 'https://test.com/image.jpg' } })),
      })),
    },
    functions: {
      invoke: vi.fn(() => Promise.resolve({ data: null, error: null })),
    },
  },
}));

// Mock sonner toast
vi.mock('sonner', () => ({
  toast: {
    success: vi.fn(),
    error: vi.fn(),
    info: vi.fn(),
    warning: vi.fn(),
  },
}));

// Cleanup after each test
afterEach(() => {
  vi.clearAllMocks();
});
