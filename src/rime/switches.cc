#include <utf8.h>

#include <rime/config.h>
#include <rime/switches.h>

namespace rime {

inline static int reset_value(ConfigItemRef& item) {
  auto reset = item["reset"];
  return reset.IsValue() ? reset.ToInt() : -1;
}

Switches::SwitchOption Switches::FindOptionFromConfigItem(
    ConfigItemRef& item,
    size_t switch_index,
    function<FindResult(SwitchOption option)> callback) {
  auto the_switch = As<ConfigMap>(*item);
  if (!the_switch)
    return {};
  auto name = item["name"];
  auto options = item["options"];
  if (name.IsValue()) {
    SwitchOption option{
        the_switch,        kToggleOption, name.ToString(),
        reset_value(item), switch_index,
    };
    if (callback(option) == kFound)
      return option;
  } else if (auto list = As<ConfigList>(*options)) {
    for (size_t option_index = 0; option_index < list->size(); ++option_index) {
      auto value = list->GetValueAt(option_index);
      if (!value)
        continue;
      SwitchOption option{
          the_switch,        kRadioGroup,  value->str(),
          reset_value(item), switch_index, option_index,
      };
      if (callback(option) == kFound)
        return option;
    }
  }
  return {};
}

Switches::SwitchOption Switches::FindOption(
    function<FindResult(SwitchOption option)> callback) {
  auto switches = (*config_)["switches"];
  if (!switches.IsList())
    return {};
  for (size_t switch_index = 0; switch_index < switches.size();
       ++switch_index) {
    auto item = switches[switch_index];
    if (!item.IsMap())
      continue;
    auto option = FindOptionFromConfigItem(item, switch_index, callback);
    if (option.found())
      return option;
  }
  return {};
}

Switches::SwitchOption Switches::OptionByName(const string& option_name) {
  return FindOption([&option_name](SwitchOption option) {
    return option.option_name == option_name ? kFound : kContinue;
  });
}

Switches::SwitchOption Switches::ByIndex(size_t switch_index) {
  auto switches = (*config_)["switches"];
  if (!switches.IsList())
    return {};
  if (switches.size() <= switch_index)
    return {};
  auto item = switches[switch_index];
  return FindOptionFromConfigItem(
      item, switch_index,
      // return the very first found option.
      [](SwitchOption /*option*/) { return kFound; });
}

Switches::SwitchOption Switches::Cycle(const SwitchOption& current) {
  if (!current.found())
    return {};
  auto options = As<ConfigList>(current.the_switch->Get("options"));
  if (!options || current.option_index >= options->size())
    return {};
  // Keep the original indices so labels and reset values stay aligned.
  size_t index = current.option_index;
  while ((index = (index + 1) % options->size()) != current.option_index) {
    if (auto value = options->GetValueAt(index)) {
      return {current.the_switch,  current.type,         value->str(),
              current.reset_value, current.switch_index, index};
    }
  }
  return {};
}

Switches::SwitchOption Switches::Reset(const SwitchOption& current) {
  if (!current.found())
    return {};
  size_t default_state = (current.reset_value >= 0) ? current.reset_value : 0;
  if (auto options = As<ConfigList>(current.the_switch->Get("options"))) {
    auto value = options->GetValueAt(default_state);
    if (!value || default_state == current.option_index)
      return {};
    return {
        current.the_switch,  current.type,         value->str(),
        current.reset_value, current.switch_index, default_state,
    };
  }
  return {};
}

Switches::SwitchOption Switches::FindRadioGroupOption(
    an<ConfigMap> the_switch,
    function<FindResult(SwitchOption option)> callback) {
  if (!the_switch)
    return {};
  if (auto options = As<ConfigList>(the_switch->Get("options"))) {
    for (size_t j = 0; j < options->size(); ++j) {
      auto value = options->GetValueAt(j);
      if (!value)
        continue;
      SwitchOption option{
          the_switch, kRadioGroup, value->str(),
          0,  // unknown
          0,  // unknown
          j,
      };
      if (callback(option) == kFound)
        return option;
    }
  }
  return {};
}

inline static size_t first_unicode_byte_length(const string& str) {
  if (str.empty()) {
    return 0;
  }
  const char* start = str.c_str();
  const char* end = start;
  utf8::unchecked::next(end);
  return end - start;
}

StringSlice Switches::GetStateLabel(an<ConfigMap> the_switch,
                                    size_t state_index,
                                    bool abbreviated) {
  if (!the_switch)
    return {nullptr, 0};
  auto states = As<ConfigList>(the_switch->Get("states"));
  auto state = states ? states->GetValueAt(state_index) : nullptr;
  if (!state)
    return {nullptr, 0};
  if (abbreviated) {
    if (auto abbrev = As<ConfigList>(the_switch->Get("abbrev"))) {
      if (auto value = abbrev->GetValueAt(state_index))
        return {value->str().c_str(), value->str().length()};
    }
    return {state->str().c_str(), first_unicode_byte_length(state->str())};
  }
  return {state->str().c_str(), state->str().length()};
}

StringSlice Switches::GetStateLabel(const string& option_name,
                                    int state,
                                    bool abbreviated) {
  auto the_option = OptionByName(option_name);
  if (!the_option.found()) {
    return {nullptr, 0};
  }
  if (the_option.type == kToggleOption) {
    size_t state_index = static_cast<size_t>(state);
    return GetStateLabel(the_option.the_switch, state_index, abbreviated);
  }
  if (the_option.type == kRadioGroup) {
    // if the query is a deselected option among the radio group, do not
    // display its state label; only show the selected option.
    return state ? GetStateLabel(the_option.the_switch, the_option.option_index,
                                 abbreviated)
                 : StringSlice{nullptr, 0};
  }
  return {nullptr, 0};
}

}  // namespace rime
