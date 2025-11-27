import i18next from 'i18next';
import resourcesToBackend from 'i18next-resources-to-backend';
import LanguageDetector from 'i18next-browser-languagedetector';
import type { i18n as i18nType } from 'i18next';
import { writable } from 'svelte/store';

import { APP_NAME } from '$lib/constants';

const BRAND_DISPLAY_NAME = APP_NAME;
const BRAND_DISPLAY_LOWER = BRAND_DISPLAY_NAME.toLowerCase();
const BRAND_COMPACT = BRAND_DISPLAY_NAME.replace(/[\s-]+/g, '');
const BRAND_COMPACT_LOWER = BRAND_COMPACT.toLowerCase();

const replaceBrandTokens = (text: string) => {
	let updated = text;
	const replacements: Array<[RegExp, string]> = [
		[/Open[\s-]?WebUI/g, BRAND_DISPLAY_NAME],
		[/open[\s-]?webui/g, BRAND_DISPLAY_LOWER],
		[/OpenWebUI/g, BRAND_COMPACT],
		[/openwebui/g, BRAND_COMPACT_LOWER]
	];

	for (const [pattern, value] of replacements) {
		updated = updated.replace(pattern, value);
	}

	return updated;
};

const applyBranding = <T>(value: T): T => {
	if (typeof value === 'string') {
		return replaceBrandTokens(value) as T;
	}

	if (Array.isArray(value)) {
		return value.map((entry) => (typeof entry === 'string' ? replaceBrandTokens(entry) : entry)) as T;
	}

	return value;
};

const originalTranslate = i18next.t.bind(i18next);
i18next.t = ((...args) => {
	const result = originalTranslate(...args);
	return applyBranding(result);
}) as typeof i18next.t;

const createI18nStore = (i18n: i18nType) => {
	const i18nWritable = writable(i18n);

	i18n.on('initialized', () => {
		i18nWritable.set(i18n);
	});
	i18n.on('loaded', () => {
		i18nWritable.set(i18n);
	});
	i18n.on('added', () => i18nWritable.set(i18n));
	i18n.on('languageChanged', () => {
		i18nWritable.set(i18n);
	});
	return i18nWritable;
};

const createIsLoadingStore = (i18n: i18nType) => {
	const isLoading = writable(false);

	// if loaded resources are empty || {}, set loading to true
	i18n.on('loaded', (resources) => {
		// console.log('loaded:', resources);
		isLoading.set(Object.keys(resources).length === 0);
	});

	// if resources failed loading, set loading to true
	i18n.on('failedLoading', () => {
		isLoading.set(true);
	});

	return isLoading;
};

export const initI18n = (defaultLocale?: string | undefined) => {
	const detectionOrder = defaultLocale
		? ['querystring', 'localStorage']
		: ['querystring', 'localStorage', 'navigator'];
	const fallbackDefaultLocale = defaultLocale ? [defaultLocale] : ['en-US'];

	const loadResource = (language: string, namespace: string) =>
		import(`./locales/${language}/${namespace}.json`);

	i18next
		.use(resourcesToBackend(loadResource))
		.use(LanguageDetector)
		.init({
			debug: false,
			detection: {
				order: detectionOrder,
				caches: ['localStorage'],
				lookupQuerystring: 'lang',
				lookupLocalStorage: 'locale'
			},
			fallbackLng: {
				default: fallbackDefaultLocale
			},
			ns: 'translation',
			returnEmptyString: false,
			interpolation: {
				escapeValue: false // not needed for svelte as it escapes by default
			}
		});

	const lang = i18next?.language || defaultLocale || 'en-US';
	document.documentElement.setAttribute('lang', lang);
};

const i18n = createI18nStore(i18next);
const isLoadingStore = createIsLoadingStore(i18next);

export const getLanguages = async () => {
	const languages = (await import(`./locales/languages.json`)).default;
	return languages;
};
export const changeLanguage = (lang: string) => {
	document.documentElement.setAttribute('lang', lang);
	i18next.changeLanguage(lang);
};

export default i18n;
export const isLoading = isLoadingStore;
