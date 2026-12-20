// Keep modules whose only normal entry point is a shared-library constructor.
// Consumers force this one symbol from the archive; it is not called at runtime.
void rime_require_module_dict();
void rime_require_module_gears();
void rime_require_module_levers();

#ifdef RIME_SPLIT_PLUGIN
#define RIME_ANCHOR_NAME_(name) rime_require_module_##name
#define RIME_ANCHOR_NAME(name) RIME_ANCHOR_NAME_(name)
void RIME_ANCHOR_NAME(RIME_SPLIT_PLUGIN)();
#endif

extern "C" void rime_split_link_anchor() {
  rime_require_module_dict();
  rime_require_module_gears();
  rime_require_module_levers();
#ifdef RIME_SPLIT_PLUGIN
  RIME_ANCHOR_NAME(RIME_SPLIT_PLUGIN)();
#endif
}
