require 'spec_helper'

describe 'ima::policy' do
  on_supported_os.each do |os, os_facts|
    context "on #{os}" do
      let(:facts) do
        os_facts.merge(init_systems: ['systemd'])
      end

      # puppet_log_t does not exist on EL10, so it is not excluded there
      def expected_policy(name)
        policy = File.read("spec/files/#{name}_ima_policy.conf")
        return policy if facts.dig(:os, :release, :major).to_i < 10

        policy.sub(%r{^# selinux context puppet_log_t\n(?:dont_\w+ obj_type=puppet_log_t\n)+}, '')
      end

      context 'with default params' do
        context 'nothing else set' do
          it { is_expected.to compile.with_all_deps }
          it { is_expected.to create_class('ima::policy') }
          it { is_expected.to contain_class('ima') }
          it { is_expected.to create_file('/etc/ima').with_ensure('directory') }
          it do
            is_expected.to create_file('/etc/ima/policy.conf')
              .with_content(expected_policy('default'))
          end
          it { is_expected.to create_exec('systemd_load_policy') }
          it do
            is_expected.to create_exec('import_ima_rules_daemon_reload')
              .with_refreshonly(true)
              .that_subscribes_to('File[/usr/lib/systemd/system/import_ima_rules.service]')
          end
          it do
            is_expected.to create_service('import_ima_rules.service')
              .with_ensure('stopped')
              .without_enable
              .that_requires('Exec[import_ima_rules_daemon_reload]')
          end
          it { is_expected.not_to contain_reboot_notify('ima_policy') }

          context 'with ima enabled' do
            let(:facts) do
              os_facts.merge(
                init_systems: ['systemd'],
                cmdline: { ima: 'on' },
              )
            end

            it {
              is_expected.to create_exec('load_ima_policy')
                .with_command('cat /etc/ima/policy.conf > /sys/kernel/security/ima/policy')
            }
          end
        end

        context 'with an selinux policy disabled' do
          let(:params) do
            {
              dont_watch_lastlog_t: false,
            }
          end

          it { is_expected.to compile.with_all_deps }
          it do
            is_expected.to create_file('/etc/ima/policy.conf')
              .with_content(expected_policy('selinux'))
          end
        end

        context 'with an fsmagic disabled' do
          let(:params) do
            {
              dont_watch_binfmtfs: false,
            }
          end

          it { is_expected.to compile.with_all_deps }
          it do
            is_expected.to create_file('/etc/ima/policy.conf')
              .with_content(expected_policy('fsmagic'))
          end
        end

        context 'with custom selinux contexts' do
          let(:params) do
            {
              dont_watch_list: [ 'user_home_t', 'locale_t' ],
            }
          end

          it { is_expected.to compile.with_all_deps }
          it do
            is_expected.to create_file('/etc/ima/policy.conf')
              .with_content(expected_policy('custom'))
          end
        end

        context 'with the other ima params set' do
          let(:params) do
            {
              measure_root_read_files: true,
              measure_file_mmap: true,
              measure_bprm_check: true,
              measure_module_check: true,
              appraise_fowner: true,
            }
          end

          it { is_expected.to compile.with_all_deps }
          it do
            is_expected.to create_file('/etc/ima/policy.conf')
              .with_content(expected_policy('other').chomp)
          end
        end
      end

      [true, false].each do |value|
        context "with load_at_boot = #{value}" do
          let(:params) { { load_at_boot: value } }

          it { is_expected.to compile.with_all_deps }
          it { is_expected.to create_service('import_ima_rules.service').with_enable(value) }
        end
      end

      context 'with load_at_boot = true and ima enabled' do
        let(:facts) { os_facts.merge(init_systems: ['systemd'], cmdline: { ima: 'on' }) }
        let(:params) { { load_at_boot: true } }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.not_to contain_exec('load_ima_policy') }
        it do
          is_expected.to create_reboot_notify('ima_policy')
            .that_subscribes_to(['File[/etc/ima/policy.conf]', 'Service[import_ima_rules.service]'])
        end
      end

      context 'with load_at_boot = true and ima not enabled' do
        let(:params) { { load_at_boot: true } }

        it { is_expected.not_to contain_reboot_notify('ima_policy') }
        it { is_expected.not_to contain_exec('load_ima_policy') }
      end

      context 'with load_at_boot = false and ima enabled' do
        let(:facts) { os_facts.merge(init_systems: ['systemd'], cmdline: { ima: 'on' }) }
        let(:params) { { load_at_boot: false } }

        it { is_expected.to create_exec('load_ima_policy') }
        it { is_expected.not_to contain_reboot_notify('ima_policy') }
      end

      context 'with manage = false' do
        let(:params) do
          {
            manage: false,
          }
        end

        it { is_expected.to create_class('ima::policy') }
        it { is_expected.to create_file('/usr/lib/systemd/system/import_ima_rules.service').with_ensure('absent') }
        it do
          is_expected.to create_service('import_ima_rules.service').with(
            ensure: 'stopped',
            enable: false,
          ).that_comes_before('File[/usr/lib/systemd/system/import_ima_rules.service]')
        end
      end
    end
  end
end
