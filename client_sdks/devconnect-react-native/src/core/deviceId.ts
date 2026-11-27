const KEY = '__dc_install_id';
const VALID = /^[\w-]{8,64}$/;

/**
 * This install's device id, kept in react-native-mmkv or AsyncStorage when
 * the app has either. Without them it's [fallback], a random id for this
 * launch: never the same on two simulators, emulators or same-model phones.
 */
export async function loadInstallId(fallback: string): Promise<string> {
  try {
    const mmkvModule = require('react-native-mmkv');
    const mmkv = typeof mmkvModule.createMMKV === 'function'
      ? mmkvModule.createMMKV({ id: 'devconnect' })
      : new mmkvModule.MMKV({ id: 'devconnect' });
    const id = mmkv.getString(KEY);
    if (typeof id === 'string' && VALID.test(id)) return id;
    mmkv.set(KEY, fallback);
    return fallback;
  } catch (_) {}
  try {
    const AsyncStorage = require('@react-native-async-storage/async-storage')?.default;
    if (AsyncStorage) {
      const id = await AsyncStorage.getItem(KEY);
      if (typeof id === 'string' && VALID.test(id)) return id;
      await AsyncStorage.setItem(KEY, fallback);
    }
  } catch (_) {}
  return fallback;
}
