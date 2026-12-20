#include <stdio.h>
#include <string.h>

#include <rime_api.h>

int main(int argc, char** argv) {
  if (argc != 3) {
    fprintf(stderr, "usage: %s USER_DATA_DIR SHARED_DATA_DIR\n", argv[0]);
    return 2;
  }
  RimeApi* api = rime_get_api();
  RIME_STRUCT(RimeTraits, traits);
  traits.user_data_dir = argv[1];
  traits.shared_data_dir = argv[2];
  api->setup(&traits);
  api->initialize(&traits);

  const char* plugins[] = {"lua", "octagram", "predict"};
  for (size_t i = 0; i < sizeof(plugins) / sizeof(plugins[0]); ++i) {
    if (!api->find_module(plugins[i])) {
      fprintf(stderr, "plugin was not automatically loaded: %s\n", plugins[i]);
      api->finalize();
      return 1;
    }
  }

  RimeSessionId session = api->create_session();
  int ok = 0;
  if (session && api->select_schema(session, "package_smoke")) {
    api->set_option(session, "simplification", 1);
    if (api->set_input(session, "a")) {
      RIME_STRUCT(RimeContext, context);
      if (api->get_context(session, &context)) {
        const char* expected = "\xe7\x94\xb5\xe8\xaf\x9d\xe5\x8f\xb7\xe7\xa0\x81";
        for (int i = 0; i < context.menu.num_candidates; ++i) {
          const char* text = context.menu.candidates[i].text;
          if (text && strcmp(text, expected) == 0)
            ok = 1;
        }
        api->free_context(&context);
      }
    }
  }
  if (session)
    api->destroy_session(session);
  api->finalize();
  if (!ok) {
    fprintf(stderr, "Lua candidate did not convert using packaged OpenCC data\n");
    return 1;
  }
  puts("Packaged plugins and OpenCC conversion work.");
  return 0;
}
