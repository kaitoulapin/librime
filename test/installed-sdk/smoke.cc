#include <initializer_list>

#include <rime_api.h>

int main(int argc, char** argv) {
  auto* api = rime_get_api();
  if (!api || !api->get_version())
    return 1;

  api->setup(nullptr);
  for (auto module : {"core", "dict", "gears", "levers"}) {
    if (!RimeFindModule(module))
      return 2;
  }

  api->initialize(nullptr);
  if (argc > 1 && !RimeFindModule(argv[1])) {
    api->finalize();
    return 4;
  }
  auto session = api->create_session();
  if (session)
    api->destroy_session(session);
  api->finalize();
  return session ? 0 : 3;
}
