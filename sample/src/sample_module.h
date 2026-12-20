#ifndef SAMPLE_MODULE_H_
#define SAMPLE_MODULE_H_

#if defined(_WIN32) && defined(RIME_SAMPLE_EXPORTS)
#define RIME_SAMPLE_API __declspec(dllexport)
#elif defined(_WIN32) && defined(RIME_SAMPLE_IMPORTS)
#define RIME_SAMPLE_API __declspec(dllimport)
#else
#define RIME_SAMPLE_API
#endif

// Link the registration unit even when the sample is a static archive.
RIME_SAMPLE_API void rime_require_module_sample();

#endif  // SAMPLE_MODULE_H_
